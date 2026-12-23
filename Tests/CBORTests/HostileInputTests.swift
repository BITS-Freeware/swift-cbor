import XCTest
@testable import CBOR

/// Regression tests for inputs that used to crash or take unbounded time.
final class HostileInputTests: XCTestCase {

    // MARK: - Tag nesting

    func testDeepTagNestingThrowsInsteadOfOverflowing() {
        let bytes = [UInt8](repeating: 0xC1, count: 200_000) + [0x00]
        XCTAssertThrowsError(try CBORValueDecoder().decode(bytes)) { error in
            XCTAssertEqual((error as? CBORDecodingError)?.kind, .depthLimitExceeded)
        }
    }

    func testTagsCountAgainstMaxDepth() throws {
        let limits = CBORValueDecoder.Limits(maxDepth: 3, maxInputBytes: 1 << 20)
        let decoder = CBORValueDecoder(limits: limits)
        _ = try decoder.decode([0xC1, 0xC1, 0xC1, 0x00])
        XCTAssertThrowsError(try decoder.decode([0xC1, 0xC1, 0xC1, 0xC1, 0x00]))
    }

    func testTagsInsideArraysThrow() {
        var bytes: [UInt8] = []
        for _ in 0..<50 {
            bytes.append(0x81)
            bytes.append(contentsOf: [UInt8](repeating: 0xC1, count: 2000))
        }
        bytes.append(0x00)
        XCTAssertThrowsError(try CBORValueDecoder().decode(bytes))
    }

    // MARK: - Codable

    private struct AnyKeys: Decodable {
        let keys: [Int?]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            keys = c.allKeys.map(\.intValue)
        }
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }

    func testHugeNegativeIntegerKeyDoesNotTrap() throws {
        // Negative integer keys -(n + 1) for n = 2^63, 2^63 - 1 and 2^64 - 1.
        // Only n = 2^63 - 1 (Int.min) fits in Int; the others are left out.
        for (payload, expected): ([UInt8], [Int?]) in [
            ([0x80, 0, 0, 0, 0, 0, 0, 0], []),
            ([0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], [Int.min]),
            ([0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], []),
        ] {
            let bytes: [UInt8] = [0xA1, 0x3B] + payload + [0x01]
            XCTAssertEqual(try CBORDecoder().decode(AnyKeys.self, from: bytes).keys, expected)
        }
    }

    func testLargeMapDecodesInLinearTime() throws {
        let n = 20_000
        var map: [(key: CBORValue, value: CBORValue)] = []
        for i in 0..<n { map.append((.text("k\(i)"), .uint(UInt64(i)))) }
        let bytes = try CBORValueEncoder().encode(.map(map))
        let start = Date()
        let decoded = try CBORDecoder().decode([String: Int].self, from: bytes)
        XCTAssertEqual(decoded.count, n)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testCodableDecoderHonorsLimits() {
        let decoder = CBORDecoder(limits: .init(maxDepth: 2, maxInputBytes: 1 << 20))
        XCTAssertThrowsError(try decoder.decode([[[Int]]].self, from: [0x81, 0x81, 0x81, 0x80]))
    }

    // MARK: - Stream decoder

    func testStreamDecoderEnforcesMaxInputBytes() throws {
        var decoder = CBORStreamDecoder(limits: .init(maxDepth: 100, maxInputBytes: 100))
        // A byte string declaring 1 MiB, fed 100_000 bytes of it.
        decoder.feed([0x5A, 0x00, 0x10, 0x00, 0x00])
        decoder.feed([UInt8](repeating: 0, count: 100_000))
        XCTAssertThrowsError(try decoder.next()) { error in
            XCTAssertEqual((error as? CBORDecodingError)?.kind, .sizeLimitExceeded)
        }
    }

    func testStreamDecoderStillDecodesManySmallItemsUnderTinyLimit() throws {
        var decoder = CBORStreamDecoder(limits: .init(maxDepth: 100, maxInputBytes: 4))
        decoder.feed([UInt8](repeating: 0x01, count: 1000))
        var count = 0
        while let _ = try decoder.next() { count += 1 }
        XCTAssertEqual(count, 1000)
    }

    func testStreamDecoderRejectsDeepTags() {
        var decoder = CBORStreamDecoder()
        decoder.feed([UInt8](repeating: 0xC1, count: 100_000))
        XCTAssertThrowsError(try decoder.next())
    }

    // MARK: - Encoder and diagnostic depth

    private func deepArray(_ depth: Int) -> CBORValue {
        var v = CBORValue.uint(0)
        for _ in 0..<depth { v = .array([v]) }
        return v
    }

    func testEncoderThrowsOnDeepValue() {
        XCTAssertThrowsError(try CBORValueEncoder().encode(deepArray(1000))) { error in
            XCTAssertEqual((error as? CBOREncodingError)?.kind, .depthLimitExceeded)
        }
        XCTAssertNoThrow(try CBORValueEncoder().encode(deepArray(200)))
        XCTAssertNoThrow(try CBORValueEncoder(maxDepth: 1000).encode(deepArray(900)))
    }

    func testEncoderThrowsOnDeepMapKeyInDeterministicMode() {
        let v = CBORValue.map([(key: deepArray(1000), value: .uint(1))])
        XCTAssertThrowsError(try CBORValueEncoder(mode: .deterministic).encode(v))
    }

    func testDiagnosticWriteIsDepthLimited() {
        let text = CBORDiagnostic.write(deepArray(1000))
        XCTAssertTrue(text.contains("..."))
        XCTAssertThrowsError(try CBORDiagnostic.writeChecked(deepArray(1000)))
        XCTAssertEqual(try CBORDiagnostic.writeChecked(deepArray(2)), "[[0]]")
    }

    func testDiagnosticReadIsDepthLimited() {
        let text = String(repeating: "[", count: 100_000)
        XCTAssertThrowsError(try CBORDiagnostic.read(text)) { error in
            XCTAssertEqual(error as? CBORDiagnostic.DiagnosticError, .depthLimitExceeded(256))
        }
        let tags = String(repeating: "1(", count: 100_000)
        XCTAssertThrowsError(try CBORDiagnostic.read(tags))
    }

    // MARK: - Deterministic NaN

    func testDeterministicEncodingReducesNaN() throws {
        let enc = CBORValueEncoder(mode: .deterministic)
        XCTAssertEqual(try enc.encode(.double(.nan)), [0xF9, 0x7E, 0x00])
        XCTAssertEqual(try enc.encode(.single(.nan)), [0xF9, 0x7E, 0x00])
        XCTAssertEqual(try enc.encode(.half(.nan)), [0xF9, 0x7E, 0x00])
    }
}

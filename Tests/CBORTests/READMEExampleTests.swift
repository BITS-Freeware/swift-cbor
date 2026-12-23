import XCTest
import Foundation
@testable import CBOR

/// Locks the examples in README.md to the real API: if the public surface
/// changes so an example stops compiling or passing, this test fails.
final class READMEExampleTests: XCTestCase {
    func testValueModelAndEquality() {
        let a = CBORValue.map([
            (key: .text("name"), value: .text("alice")),
            (key: .text("age"), value: .uint(30)),
        ])
        let sameOrder = CBORValue.map([
            (key: .text("name"), value: .text("alice")),
            (key: .text("age"), value: .uint(30)),
        ])
        let differentOrder = CBORValue.map([
            (key: .text("age"), value: .uint(30)),
            (key: .text("name"), value: .text("alice")),
        ])
        // The order of the entries does not count (RFC 8949 section 5.6.1).
        XCTAssertEqual(a, sameOrder)
        XCTAssertEqual(a, differentOrder)
    }

    func testEncodeDeterministic() throws {
        let value = CBORValue.map([
            (key: .text("name"), value: .text("alice")),
            (key: .text("age"), value: .uint(30)),
        ])
        let encoder = CBORValueEncoder(mode: .deterministic)
        let bytes = try encoder.encode(value)
        XCTAssertFalse(bytes.isEmpty)
        // Deterministic: encoding twice gives identical bytes.
        XCTAssertEqual(bytes, try encoder.encode(value))
    }

    func testDecodeRoundTrip() throws {
        let value = CBORValue.array([.uint(1), .text("two"), .trueValue])
        let bytes = try CBORValueEncoder(mode: .deterministic).encode(value)
        let (decoded, end) = try CBORValueDecoder().decode(bytes)
        XCTAssertEqual(decoded, value)
        XCTAssertEqual(end, bytes.count)
    }

    func testDiagnosticRoundTrip() throws {
        let value = CBORValue.map([(key: .text("k"), value: .bytes([1, 2, 3]))])
        let text = CBORDiagnostic.write(value)
        let back = try CBORDiagnostic.read(text)
        XCTAssertEqual(back, value)
    }

    func testCodableRoundTrip() throws {
        struct Point: Codable, Equatable {
            var x: Int
            var y: Int
        }
        let encoder = CBOREncoder()
        let data = try encoder.encode(Point(x: 3, y: 4))
        let decoder = CBORDecoder()
        let point = try decoder.decode(Point.self, from: data)
        XCTAssertEqual(point, Point(x: 3, y: 4))
    }

    func testCodableStrategies() throws {
        struct D: Codable, Equatable {
            var when: Date
        }
        let date = Date(timeIntervalSince1970: 1_000_000)
        let encStrategies: [CBOREncoder.DateEncodingStrategy] = [.tag0, .tag1, .plain]
        let decStrategies: [CBORDecoder.DateDecodingStrategy] = [.tag0, .tag1, .plain]
        for (encS, decS) in zip(encStrategies, decStrategies) {
            let enc = CBOREncoder(dateEncodingStrategy: encS)
            let dec = CBORDecoder(dateDecodingStrategy: decS)
            let data = try enc.encode(D(when: date))
            let back = try dec.decode(D.self, from: data)
            XCTAssertEqual(back.when.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.5)
        }
    }

    func testTagsHelpers() {
        let dt = CBORTags.dateTime("2026-12-03T12:00:00Z")
        XCTAssertEqual(CBORTags.dateTime(from: dt), "2026-12-03T12:00:00Z")
        let big = CBORTags.bignumPositive([0x01, 0x00, 0x00])
        XCTAssertEqual(CBORTags.bignumPositive(from: big), [0x01, 0x00, 0x00])
        let uri = CBORTags.uri("https://example.com")
        XCTAssertEqual(CBORTags.uri(from: uri), "https://example.com")
    }

    func testStreamingManual() throws {
        // Encode three items, then feed them in awkward chunks.
        let items: [CBORValue] = [.uint(1), .text("hello"), .array([.uint(2), .uint(3)])]
        var all: [UInt8] = []
        for item in items {
            all.append(contentsOf: try CBORValueEncoder(mode: .deterministic).encode(item))
        }
        var decoder = CBORStreamDecoder()
        var out: [CBORValue] = []
        // Feed one byte at a time (worst case).
        for byte in all {
            decoder.feed([byte])
            while let value = try decoder.next() {
                out.append(value)
            }
        }
        try decoder.finish()
        XCTAssertEqual(out, items)
    }

    func testStreamingAsyncSequence() async throws {
        struct ArrayAsyncSequence: AsyncSequence {
            typealias Element = Data
            typealias AsyncIterator = ArrayAsyncIterator
            var elements: [Data]
            func makeAsyncIterator() -> ArrayAsyncIterator {
                ArrayAsyncIterator(elements: elements)
            }
        }
        struct ArrayAsyncIterator: AsyncIteratorProtocol {
            typealias Element = Data
            var elements: [Data]
            mutating func next() async throws -> Data? {
                elements.isEmpty ? nil : elements.removeFirst()
            }
        }
        let items: [CBORValue] = [.uint(7), .text("x")]
        var all: [UInt8] = []
        for item in items {
            all.append(contentsOf: try CBORValueEncoder(mode: .deterministic).encode(item))
        }
        // Split into 2-byte chunks.
        var chunks: [Data] = []
        var i = 0
        while i < all.count {
            let end = min(i + 2, all.count)
            chunks.append(Data(all[i..<end]))
            i = end
        }
        var collected: [CBORValue] = []
        for try await value in CBORStreamDecoder.items(from: ArrayAsyncSequence(elements: chunks)) {
            collected.append(value)
        }
        XCTAssertEqual(collected, items)
    }
}

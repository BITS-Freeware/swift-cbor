import XCTest
@testable import CBOR

/// RFC 8949 section 4.1 (preferred serialization) and 4.2.1 (core
/// deterministic encoding): shortest heads, shortest floats that keep the
/// value, definite lengths, and map keys sorted by their encoded bytes.
final class DeterministicEncodingTests: XCTestCase {
    private let det = CBORValueEncoder(mode: .deterministic)
    private let pref = CBORValueEncoder(mode: .preferred)

    private func hex(_ v: CBORValue, _ enc: CBORValueEncoder) throws -> String {
        VectorHarness.bytesToHex(try enc.encode(v))
    }

    func testHeadsUseTheShortestArgument() throws {
        let cases: [(UInt64, String)] = [
            (0, "00"), (23, "17"), (24, "1818"), (255, "18ff"), (256, "190100"),
            (65535, "19ffff"), (65536, "1a00010000"), (4294967295, "1affffffff"),
            (4294967296, "1b0000000100000000"), (UInt64.max, "1bffffffffffffffff"),
        ]
        func withMajor(_ major: UInt8, _ hex: String) -> String {
            var bytes = VectorHarness.hexToBytes(hex)
            bytes[0] |= major << 5
            return VectorHarness.bytesToHex(bytes)
        }
        for (n, expected) in cases {
            XCTAssertEqual(try hex(.uint(n), det), expected)
            // The same head rule for negative integers and tags.
            XCTAssertEqual(try hex(.negint(n), det), withMajor(1, expected))
            XCTAssertEqual(String(try hex(.tag(n, .uint(0)), det).dropLast(2)), withMajor(6, expected))
        }
        XCTAssertEqual(try hex(.bytes([UInt8](repeating: 0, count: 24)), det).prefix(4), "5818")
        XCTAssertEqual(try hex(.text(String(repeating: "a", count: 256)), det).prefix(6), "790100")
        XCTAssertEqual(try hex(.array([CBORValue](repeating: .null, count: 23)), det).prefix(2), "97")
        XCTAssertEqual(try hex(.array([CBORValue](repeating: .null, count: 24)), det).prefix(4), "9818")
    }

    func testFloatsUseTheShortestFormThatKeepsTheValue() throws {
        let cases: [(CBORValue, String)] = [
            (.double(0.0), "f90000"), (.double(-0.0), "f98000"), (.double(1.0), "f93c00"),
            (.double(1.5), "f93e00"), (.double(65504.0), "f97bff"), (.double(65505.0), "fa477fe100"),
            (.double(5.960464477539063e-8), "f90001"), (.double(100000.0), "fa47c35000"),
            (.double(3.4028234663852886e+38), "fa7f7fffff"), (.double(1.1), "fb3ff199999999999a"),
            (.double(.infinity), "f97c00"), (.double(-.infinity), "f9fc00"),
            (.single(1.5), "f93e00"), (.single(0.1), "fa3dcccccd"), (.half(1.0), "f93c00"),
        ]
        for (v, expected) in cases {
            XCTAssertEqual(try hex(v, det), expected, "\(v)")
            XCTAssertEqual(try hex(v, pref), expected, "\(v)")
        }
    }

    func testNaNIsShortenedOnlyWhenSignAndPayloadSurvive() throws {
        // RFC 8949 section 4.1: a shorter NaN encoding is used when padding
        // its significand with zeros gives back the original NaN; the default
        // quiet NaN becomes f97e00 (Appendix A lists only f97e00 as preferred).
        for enc in [det, pref] {
            XCTAssertEqual(try hex(.double(.nan), enc), "f97e00")
            XCTAssertEqual(try hex(.single(.nan), enc), "f97e00")
            XCTAssertEqual(try hex(.half(.nan), enc), "f97e00")
            XCTAssertEqual(try hex(.double(-.nan), enc), "f9fe00")
            for bits: UInt64 in [0x7FF8_0000_0000_0001, 0x7FF0_0000_0000_0001, 0xFFF8_0000_0001_0000,
                                 0x7FF8_0400_0000_0000, 0x7FFF_FFFF_E000_0000] {
                let bytes = try enc.encode(.double(Double(bitPattern: bits)))
                let back = try CBORValueDecoder().decode(bytes).value
                let backBits: UInt64
                switch back {
                case .half(let h): backBits = Double(h).bitPattern
                case .single(let f): backBits = Double(f).bitPattern
                case .double(let d): backBits = d.bitPattern
                default: return XCTFail("not a float")
                }
                // Widening may quiet a signalling NaN, so compare what the
                // decoder can see: the bytes must decode to the same bits
                // when they were not shortened.
                if bytes.count == 9 { XCTAssertEqual(backBits, bits) }
                XCTAssertTrue(Double(bitPattern: backBits).isNaN)
                XCTAssertEqual(back, .double(Double(bitPattern: bits)), String(bits, radix: 16))
            }
        }
    }

    func testSignallingNaNKeepsItsExactBits() throws {
        // Widening a signalling NaN to Double sets its quiet bit, so the
        // shortening rule must compare raw bits, not converted values.
        for enc in [det, pref] {
            XCTAssertEqual(try hex(.single(Float32(bitPattern: 0x7F80_8000)), enc), "f97c04")
            XCTAssertEqual(try hex(.single(Float32(bitPattern: 0x7F80_0001)), enc), "fa7f800001")
            XCTAssertEqual(try hex(.single(Float32(bitPattern: 0xFFA0_0000)), enc), "f9fd00")
            XCTAssertEqual(try hex(.double(Double(bitPattern: 0x7FF0_0400_0000_0000)), enc), "f97c01")
            XCTAssertEqual(try hex(.double(Double(bitPattern: 0x7FF0_0000_2000_0000)), enc), "fa7f800001")
            XCTAssertEqual(try hex(.double(Double(bitPattern: 0x7FF0_0000_1000_0000)), enc), "fb7ff0000010000000")
        }
        let bytes = try det.encode(.single(Float32(bitPattern: 0x7F80_0001)))
        guard case .single(let f) = try CBORValueDecoder().decode(bytes).value else { return XCTFail("not single") }
        XCTAssertEqual(f.bitPattern, 0x7F80_0001)
        XCTAssertEqual(try CBORValueDecoder().decode(try det.encode(.single(Float32(bitPattern: 0x7F80_8000)))).value,
                       .single(Float32(bitPattern: 0x7F80_8000)))
    }

    func testMapKeysAreSortedByTheirEncodedBytes() throws {
        // The example order from RFC 8949 section 4.2.1.
        let ordered: [CBORValue] = [.uint(10), .uint(100), .negint(0), .text("z"), .text("aa"),
                                .array([.uint(100)]), .array([.negint(0)]), .falseValue]
        var rng = SystemIndependentShuffle(seed: 7)
        for _ in 0..<20 {
            let shuffled = rng.shuffle(ordered)
            let v = CBORValue.map(shuffled.map { (key: $0, value: .null) })
            let back = try CBORValueDecoder().decode(try det.encode(v)).value
            guard case .map(let entries) = back else { return XCTFail("not a map") }
            XCTAssertEqual(entries.map(\.key), ordered)
            // Preferred serialization keeps insertion order.
            guard case .map(let kept) = try CBORValueDecoder().decode(try pref.encode(v)).value else {
                return XCTFail("not a map")
            }
            XCTAssertEqual(kept.map(\.key), shuffled)
        }
        // Nested maps are sorted too.
        let nested = CBORValue.array([.map([(key: .text("b"), value: .map([(key: .uint(2), value: .null),
                                                                          (key: .uint(1), value: .null)])),
                                        (key: .text("a"), value: .null)])])
        XCTAssertEqual(try hex(nested, det), "81a26161f66162a201f602f6")
    }

    func testIndefiniteInputBecomesDefinite() throws {
        for (input, expected) in [("5f42010243030405ff", "450102030405"),
                                  ("7f657374726561646d696e67ff", "6973747265616d696e67"),
                                  ("9f018202039f0405ffff", "83018202038204" + "05"),
                                  ("bf6346756ef563416d7421ff", "a263416d74216346756ef5")] {
            let v = try CBORValueDecoder().decode(VectorHarness.hexToBytes(input)).value
            XCTAssertEqual(try hex(v, det), expected, input)
        }
    }
}

/// A tiny seeded shuffle so the test does not depend on the system RNG.
struct SystemIndependentShuffle {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func shuffle<T>(_ a: [T]) -> [T] {
        var a = a
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            a.swapAt(i, Int(next() % UInt64(i + 1)))
        }
        return a
    }
}

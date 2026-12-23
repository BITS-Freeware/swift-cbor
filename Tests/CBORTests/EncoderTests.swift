import Foundation
import XCTest
@testable import CBOR

/// Deterministic PRNG (SplitMix64) for reproducible random-value tests.
private struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// M3 encoder tests: preferred and deterministic serialization.
final class EncoderTests: XCTestCase {

    // MARK: - Preferred serialization (shortest forms)

    func testShortestIntegerForms() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // ai 0...23: value in the head byte, no payload.
        XCTAssertEqual(try enc.encode(.uint(0)), [0x00])
        XCTAssertEqual(try enc.encode(.uint(23)), [0x17])
        // ai 24: 1-byte payload.
        XCTAssertEqual(try enc.encode(.uint(24)), [0x18, 0x18])
        XCTAssertEqual(try enc.encode(.uint(0xff)), [0x18, 0xff])
        // ai 25: 2-byte payload.
        XCTAssertEqual(try enc.encode(.uint(0x100)), [0x19, 0x01, 0x00])
        XCTAssertEqual(try enc.encode(.uint(0xffff)), [0x19, 0xff, 0xff])
        // ai 26: 4-byte payload.
        XCTAssertEqual(try enc.encode(.uint(0x10000)), [0x1a, 0x00, 0x01, 0x00, 0x00])
        XCTAssertEqual(try enc.encode(.uint(0xffffffff)), [0x1a, 0xff, 0xff, 0xff, 0xff])
        // ai 27: 8-byte payload.
        XCTAssertEqual(try enc.encode(.uint(0x100000000)), [0x1b, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
        XCTAssertEqual(try enc.encode(.uint(.max)), [0x1b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff])
        // Negative integers (major type 1). negint(n) = -(n+1).
        XCTAssertEqual(try enc.encode(.negint(0)), [0x20]) // -1
        XCTAssertEqual(try enc.encode(.negint(23)), [0x37]) // -24
        XCTAssertEqual(try enc.encode(.negint(.max)), [0x3b, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff]) // -(2^64)
    }

    func testShortestContainerLengths() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // 25-element array: length 25 < 256, so ai 24 (1-byte payload).
        let items = (0..<25).map { CBORValue.uint(UInt64($0)) }
        let out = try enc.encode(.array(items))
        XCTAssertEqual(Array(out.prefix(2)), [0x98, 0x19])
        // 256-element array: length 256 >= 256, so ai 25 (2-byte payload).
        let items256 = (0..<256).map { CBORValue.uint(UInt64($0)) }
        let out256 = try enc.encode(.array(items256))
        XCTAssertEqual(Array(out256.prefix(3)), [0x99, 0x01, 0x00])
        // 256-byte string: head byte 0x59 + 2-byte length 0x0100.
        let bytes = (0..<256).map { UInt8(truncatingIfNeeded: $0) }
        let out2 = try enc.encode(.bytes(bytes))
        XCTAssertEqual(Array(out2.prefix(3)), [0x59, 0x01, 0x00])
    }

    func testShortestFloatSelection() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // 1.0 is exactly representable as half → encode as half (0xf9 0x3c 0x00).
        XCTAssertEqual(try enc.encode(.double(1.0)), [0xf9, 0x3c, 0x00])
        // 1.5 is exactly representable as half.
        XCTAssertEqual(try enc.encode(.double(1.5)), [0xf9, 0x3e, 0x00])
        // 0.0 is exactly representable as half.
        XCTAssertEqual(try enc.encode(.double(0.0)), [0xf9, 0x00, 0x00])
        // A value not representable as half but representable as single.
        // 1.0 + 2^-16 is not a half (needs 17 bits) but is a single.
        let d = 1.0 + 0x1p-16
        let out = try enc.encode(.double(d))
        XCTAssertEqual(out.count, 5) // 0xfa + 4 bytes
        XCTAssertEqual(out[0], 0xfa)
        // A value not representable as half or single → double.
        // 1.0 + 2^-52 needs 53 bits, so it's a double.
        let d2 = 1.0 + 0x1p-52
        let out2 = try enc.encode(.double(d2))
        XCTAssertEqual(out2.count, 9) // 0xfb + 8 bytes
        XCTAssertEqual(out2[0], 0xfb)
        // .single that is exactly representable as half → half.
        XCTAssertEqual(try enc.encode(.single(1.0)), [0xf9, 0x3c, 0x00])
        // .half is always encoded as half (no further downcast).
        XCTAssertEqual(try enc.encode(.half(1.0)), [0xf9, 0x3c, 0x00])
    }

    func testSimpleValues() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // ai 0...23: 0xe0 | s.
        XCTAssertEqual(try enc.encode(.simple(0)), [0xe0])
        XCTAssertEqual(try enc.encode(.simple(16)), [0xf0])
        XCTAssertEqual(try enc.encode(.simple(21)), [0xf5])
        // ai 24: 0xf8 + s.
        XCTAssertEqual(try enc.encode(.simple(23)), [0xf7])
        // Simple values 24...31 have no well-formed encoding (RFC 8949
        // section 3.3: f8 followed by a byte below 32 is not well-formed).
        for s: UInt8 in 24...31 {
            XCTAssertThrowsError(try enc.encode(.simple(s))) {
                XCTAssertEqual(($0 as? CBOREncodingError)?.kind, .reservedSimpleValue(s))
            }
        }
        XCTAssertEqual(try enc.encode(.simple(32)), [0xf8, 0x20])
        XCTAssertEqual(try enc.encode(.simple(255)), [0xf8, 0xff])
        // Booleans, null, undefined.
        XCTAssertEqual(try enc.encode(.falseValue), [0xf4])
        XCTAssertEqual(try enc.encode(.trueValue), [0xf5])
        XCTAssertEqual(try enc.encode(.null), [0xf6])
        XCTAssertEqual(try enc.encode(.undefined), [0xf7])
    }

    func testTags() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // Tag 0 with text content.
        let out = try enc.encode(.tag(0, .text("x")))
        XCTAssertEqual(Array(out.prefix(2)), [0xc0, 0x61])
        // Tag 2^32 - 1 (ai 26, 4-byte payload, max 4-byte value).
        let out2 = try enc.encode(.tag(0xffffffff, .null))
        XCTAssertEqual(Array(out2.prefix(5)), [0xda, 0xff, 0xff, 0xff, 0xff])
        // Tag 2^32 (ai 27, 8-byte payload; exceeds 4-byte max).
        let out3 = try enc.encode(.tag(0x100000000, .null))
        XCTAssertEqual(Array(out3.prefix(9)), [0xdb, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
    }

    // MARK: - Deterministic encoding (RFC 8949 §4.2.1)

    func testDeterministicSortsMapKeysByEncodedBytes() throws {
        let enc = CBORValueEncoder(mode: .deterministic)
        // Keys: "b" (0x61 0x62), "a" (0x61 0x61), 1 (0x01).
        // Sorted by encoded bytes: 0x01 < 0x6161 < 0x6162.
        let m = CBORValue.map([
            (key: .text("b"), value: .uint(2)),
            (key: .text("a"), value: .uint(1)),
            (key: .uint(1), value: .uint(3))
        ])
        let out = try enc.encode(m)
        // Head: 0xa3 (map, 3 entries).
        XCTAssertEqual(out[0], 0xa3)
        // First key: 0x01 (uint 1).
        XCTAssertEqual(out[1], 0x01)
        // First value: 0x03 (uint 3).
        XCTAssertEqual(out[2], 0x03)
        // Second key: 0x61 0x61 ("a").
        XCTAssertEqual(Array(out[3...4]), [0x61, 0x61])
        // Second value: 0x01 (uint 1).
        XCTAssertEqual(out[5], 0x01)
        // Third key: 0x61 0x62 ("b").
        XCTAssertEqual(Array(out[6...7]), [0x61, 0x62])
        // Third value: 0x02 (uint 2).
        XCTAssertEqual(out[8], 0x02)
    }

    func testDeterministicKeepsPreferredSerialization() throws {
        let enc = CBORValueEncoder(mode: .deterministic)
        // Deterministic mode still uses shortest forms.
        XCTAssertEqual(try enc.encode(.uint(0)), [0x00])
        XCTAssertEqual(try enc.encode(.double(1.0)), [0xf9, 0x3c, 0x00])
        // Definite lengths only (no indefinite-length markers).
        let out = try enc.encode(.array([.uint(1), .uint(2)]))
        XCTAssertEqual(out[0], 0x82) // definite-length array, 2 elements
    }

    func testPreferredKeepsInsertionOrder() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        // Preferred mode keeps map keys in insertion order.
        let m = CBORValue.map([
            (key: .text("b"), value: .uint(2)),
            (key: .text("a"), value: .uint(1))
        ])
        let out = try enc.encode(m)
        // Head: 0xa2 (map, 2 entries).
        XCTAssertEqual(out[0], 0xa2)
        // First key: "b" (0x61 0x62).
        XCTAssertEqual(Array(out[1...2]), [0x61, 0x62])
        // Second key: "a" (0x61 0x61).
        XCTAssertEqual(Array(out[4...5]), [0x61, 0x61])
    }

    // MARK: - 1,000 seeded random values round-trip in both modes

    func testThousandSeededRandomValuesRoundTrip() throws {
        var rng = SplitMix64(seed: 0xC0FFEE)
        let decoder = CBORValueDecoder()
        let encPref = CBORValueEncoder(mode: .preferred)
        let encDet = CBORValueEncoder(mode: .deterministic)

        for i in 0..<1000 {
            let value = randomValue(&rng, depth: 0)
            // Preferred mode: encode → decode → equal (insertion order preserved).
            let bytesPref = try encPref.encode(value)
            let (decodedPref, endPref) = try decoder.decode(bytesPref)
            XCTAssertEqual(decodedPref, value, "preferred round-trip failed at index \(i)")
            XCTAssertEqual(endPref, bytesPref.count, "preferred decode did not consume all bytes at index \(i)")
            // Deterministic mode: encode → decode → re-encode is byte-stable.
            // (Map keys are sorted by encoded bytes, so the decoded value may
            // differ from the original in key order; the invariant is that a
            // second encode of the decoded value produces identical bytes.)
            let bytesDet = try encDet.encode(value)
            let (decodedDet, endDet) = try decoder.decode(bytesDet)
            XCTAssertEqual(endDet, bytesDet.count, "deterministic decode did not consume all bytes at index \(i)")
            let bytesDet2 = try encDet.encode(decodedDet)
            XCTAssertEqual(bytesDet2, bytesDet, "deterministic re-encode not byte-stable at index \(i)")
        }
    }

    // MARK: - Every non-oracle roundtrip vector encodes to its exact hex

    /// The 19 `roundtrip: true` vectors in `appendix_a.json` that the JSON
    /// oracle cannot construct (bignums, special floats, simple values, tags,
    /// empty/short byte strings, integer-keyed maps). The conformance test
    /// covers the other 47; this test covers these so that *every* roundtrip
    /// vector is verified to encode to its exact hex (M3 "Done when").
    func testNonOracleRoundtripVectorsEncodeToExactHex() throws {
        let enc = CBORValueEncoder(mode: .preferred)
        let cases: [(CBORValue, [UInt8])] = [
            // Bignums: tag 2 / tag 3 with a byte-string payload.
            (.tag(2, .bytes([0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])),
             [0xc2, 0x49, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]),
            (.tag(3, .bytes([0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])),
             [0xc3, 0x49, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]),
            // Special floats (half precision).
            (.half(Float16.infinity), [0xf9, 0x7c, 0x00]),
            (.half(Float16.nan), [0xf9, 0x7e, 0x00]),
            (.half(-Float16.infinity), [0xf9, 0xfc, 0x00]),
            // Simple values and undefined.
            (.undefined, [0xf7]),
            (.simple(16), [0xf0]),
            (.simple(255), [0xf8, 0xff]),
            // Tags with various content.
            (.tag(0, .text("2013-03-21T20:04:00Z")),
             [0xc0, 0x74, 0x32, 0x30, 0x31, 0x33, 0x2d, 0x30, 0x33, 0x2d, 0x32, 0x31, 0x54, 0x32, 0x30, 0x3a, 0x30, 0x34, 0x3a, 0x30, 0x30, 0x5a]),
            (.tag(1, .uint(1363896240)), [0xc1, 0x1a, 0x51, 0x4b, 0x67, 0xb0]),
            (.tag(1, .double(1363896240.5)), [0xc1, 0xfb, 0x41, 0xd4, 0x52, 0xd9, 0xec, 0x20, 0x00, 0x00]),
            (.tag(23, .bytes([0x01, 0x02, 0x03, 0x04])), [0xd7, 0x44, 0x01, 0x02, 0x03, 0x04]),
            (.tag(24, .bytes([0x64, 0x49, 0x45, 0x54, 0x46])), [0xd8, 0x18, 0x45, 0x64, 0x49, 0x45, 0x54, 0x46]),
            (.tag(32, .text("http://www.example.com")),
             [0xd8, 0x20, 0x76, 0x68, 0x74, 0x74, 0x70, 0x3a, 0x2f, 0x2f, 0x77, 0x77, 0x77, 0x2e, 0x65, 0x78, 0x61, 0x6d, 0x70, 0x6c, 0x65, 0x2e, 0x63, 0x6f, 0x6d]),
            // Byte strings: empty and short.
            (.bytes([]), [0x40]),
            (.bytes([0x01, 0x02, 0x03, 0x04]), [0x44, 0x01, 0x02, 0x03, 0x04]),
            // Map with integer keys.
            (.map([(key: .uint(1), value: .uint(2)), (key: .uint(3), value: .uint(4))]),
             [0xa2, 0x01, 0x02, 0x03, 0x04]),
            // Map with byte-string values.
            (.map([(key: .text("a"), value: .bytes([0x41])),
                   (key: .text("b"), value: .bytes([0x42])),
                   (key: .text("c"), value: .bytes([0x43])),
                   (key: .text("d"), value: .bytes([0x44])),
                   (key: .text("e"), value: .bytes([0x45]))]),
             [0xa5, 0x61, 0x61, 0x41, 0x41, 0x61, 0x62, 0x41, 0x42, 0x61, 0x63, 0x41, 0x43, 0x61, 0x64, 0x41, 0x44, 0x61, 0x65, 0x41, 0x45]),
        ]
        for (value, expected) in cases {
            let out = try enc.encode(value)
            XCTAssertEqual(out, expected, "encoding of \(value) did not match expected hex")
        }
    }

    /// Generate a random `CBORValue` using the given RNG. `depth` limits nesting.
    private func randomValue(_ rng: inout SplitMix64, depth: Int) -> CBORValue {
        let choice = rng.next() % 14
        switch choice {
        case 0: return .uint(rng.next())
        case 1: return .negint(rng.next())
        case 2:
            let len = Int(rng.next() % 200)
            return .bytes((0..<len).map { _ in UInt8(truncatingIfNeeded: rng.next()) })
        case 3:
            let len = Int(rng.next() % 100)
            let chars = (0..<len).map { _ -> Character in
                let c = UInt8(truncatingIfNeeded: rng.next())
                return Character(UnicodeScalar(Int(c % 95) + 32)!) // space...~
            }
            return .text(String(chars))
        case 4:
            let len = Int(rng.next() % 10)
            if depth >= 3 { return .array([]) }
            return .array((0..<len).map { _ in randomValue(&rng, depth: depth + 1) })
        case 5:
            let len = Int(rng.next() % 5)
            if depth >= 3 { return .map([]) }
            return .map((0..<len).map { _ in
                let key = rng.next() % 2 == 0 ? CBORValue.uint(rng.next()) : CBORValue.text("k\(rng.next() % 100)")
                return (key: key, value: randomValue(&rng, depth: depth + 1))
            })
        case 6:
            if depth >= 3 { return .tag(0, .null) }
            return .tag(rng.next() % 1000, randomValue(&rng, depth: depth + 1))
        case 7:
            // Simple values with their own encoding: 0...19 and 32...255.
            // (20...23 are false/true/null/undefined, generated below, and
            // 24...31 are reserved by RFC 8949 section 3.3.)
            let r = rng.next() % 244
            return .simple(r < 20 ? UInt8(r) : UInt8(r + 12))
        case 8: return .falseValue
        case 9: return .trueValue
        case 10: return .null
        case 11: return .undefined
        case 12:
            let bits = UInt16(truncatingIfNeeded: rng.next())
            return .half(Float16(bitPattern: bits))
        default:
            let bits = UInt32(truncatingIfNeeded: rng.next())
            return .single(Float32(bitPattern: bits))
        }
    }
}

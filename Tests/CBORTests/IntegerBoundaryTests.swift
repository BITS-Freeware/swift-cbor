import XCTest
@testable import CBOR

/// Integers at the edges of `Int`/`Int64`/`UInt64` must decode to the right
/// value or be refused cleanly; none may trap.
final class IntegerBoundaryTests: XCTestCase {

    private func decode(_ hex: String) throws -> CBORValue {
        try CBORValueDecoder().decode(VectorHarness.hexToBytes(hex)).value
    }

    // MARK: - Codable integers

    func testCodableIntRoundTripsAtBothEnds() throws {
        let values = [Int.min, Int.min + 1, -1, 0, Int.max - 1, Int.max]
        let bytes = try CBOREncoder().encode(values)
        XCTAssertEqual(try CBORDecoder().decode([Int].self, from: bytes), values)
        let wide = values.map { Int64($0) }
        XCTAssertEqual(try CBORDecoder().decode([Int64].self, from: try CBOREncoder().encode(wide)), wide)
        let unsigned: [UInt64] = [0, UInt64(Int.max), UInt64(Int.max) + 1, .max]
        XCTAssertEqual(try CBORDecoder().decode([UInt64].self, from: try CBOREncoder().encode(unsigned)),
                       unsigned)
    }

    func testCodableIntRefusesValuesJustOutsideInt() {
        // -2^63 - 1 (negint 2^63), -2^64 (negint UInt64.max), 2^63 (uint).
        for hex in ["3b8000000000000000", "3bffffffffffffffff", "1b8000000000000000"] {
            XCTAssertThrowsError(try CBORDecoder().decode(Int.self, from: VectorHarness.hexToBytes(hex)),
                                 hex)
            XCTAssertThrowsError(try CBORDecoder().decode(Int64.self, from: VectorHarness.hexToBytes(hex)),
                                 hex)
        }
        XCTAssertEqual(try CBORDecoder().decode(Int.self, from: VectorHarness.hexToBytes("3b7fffffffffffffff")),
                       Int.min)
    }

    private struct KeyList: Decodable {
        let keys: [Int?]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            keys = c.allKeys.map { $0.intValue }
        }
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }

    func testAllKeysAcrossTheInt64Boundary() throws {
        // Keys: -1, -2^63 (Int.min), -2^63 - 1, -2^64, Int.max, 2^63, UInt64.max.
        // The out-of-range ones are left out of allKeys rather than trapping.
        let hex = "a7" + "2000"
            + "3b7fffffffffffffff00" + "3b800000000000000000" + "3bffffffffffffffff00"
            + "1b7fffffffffffffff00" + "1b800000000000000000" + "1bffffffffffffffff00"
        let keys = try CBORDecoder().decode(KeyList.self, from: VectorHarness.hexToBytes(hex)).keys
        XCTAssertEqual(keys, [-1, Int.min, Int.max])
    }

    func testIntegerKeyStrategyRoundTripsExtremeKeys() throws {
        let dict: [Int: Int] = [Int.min: 1, -1: 2, 0: 3, Int.max: 4]
        let enc = CBOREncoder(keyStrategy: .byIntegerCodingKeys)
        let dec = CBORDecoder(keyStrategy: .byIntegerCodingKeys)
        XCTAssertEqual(try dec.decode([Int: Int].self, from: try enc.encode(dict)), dict)
    }

    // MARK: - Tag helpers

    func testEpochHelperHandlesMostNegativeInteger() throws {
        XCTAssertEqual(CBORTags.epoch(from: try decode("c13bffffffffffffffff")), -18446744073709551616.0)
        XCTAssertEqual(CBORTags.epoch(from: try decode("c13b7fffffffffffffff")), -9223372036854775808.0)
    }

    func testDecimalFractionHelperRefusesOutOfRangeExponent() throws {
        XCTAssertNil(CBORTags.decimalFraction(from: try decode("c4823bffffffffffffffff01")))
        XCTAssertNil(CBORTags.decimalFraction(from: try decode("c4823b800000000000000001")))
        XCTAssertNil(CBORTags.bigfloat(from: try decode("c5821bffffffffffffffff01")))
        let r = CBORTags.decimalFraction(from: try decode("c4823b7fffffffffffffff01"))
        XCTAssertEqual(r?.exponent, Int.min)
    }

    func testDecimalFractionHelperAcceptsIntMinExponent() throws {
        let v = CBORTags.decimalFraction(.uint(1), Int.min)
        XCTAssertEqual(v, .tag(4, .array([.negint(UInt64(Int.max)), .uint(1)])))
        XCTAssertEqual(CBORTags.bigfloat(from: CBORTags.bigfloat(.uint(3), Int.min))?.exponent, Int.min)
    }
}

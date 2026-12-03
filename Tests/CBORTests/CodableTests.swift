import Foundation
import XCTest
@testable import CBOR

/// M6: Codable round-trips and error coverage for `CBOREncoder`/`CBORDecoder`.
final class CodableTests: XCTestCase {

    // MARK: - Models

    struct Simple: Codable, Equatable {
        var name: String
        var count: Int
        var ratio: Double
        var flag: Bool
    }

    struct WithOptional: Codable, Equatable {
        var present: Int?
        var absent: String?
    }

    struct WithArray: Codable, Equatable {
        var items: [Int]
        var names: [String]
    }

    struct WithDict: Codable, Equatable {
        var byName: [String: Int]
        var byInt: [Int: String]
    }

    struct WithData: Codable, Equatable {
        var blob: Data
    }

    struct WithDecimal: Codable, Equatable {
        var price: Decimal
    }

    struct WithDate: Codable, Equatable {
        var when: Date
    }

    enum SimpleEnum: String, Codable {
        case alpha, beta
    }

    enum Associated: Codable, Equatable {
        case none
        case some(Int)
        case pair(String, Double)
    }

    struct Nested: Codable, Equatable {
        var id: Int
        var inner: Simple
        var tags: [String]
    }

    /// COSE/CWT-style model: integer raw-value keys.
    struct IntKeyed: Codable, Equatable {
        enum CodingKeys: Int, CodingKey {
            case one = 1
            case two = 2
        }
        var one: String
        var two: Int
    }

    /// A nested model whose keys are integer raw values, so it can be
    /// round-tripped under both key strategies (Done-when for M6).
    struct NestedIntKeyed: Codable, Equatable {
        enum CodingKeys: Int, CodingKey {
            case id = 1
            case inner = 2
            case tags = 3
        }
        var id: Int
        var inner: IntKeyed
        var tags: [String]
    }

    // MARK: - Helpers

    private func roundTrip<T: Codable & Equatable>(_ value: T,
                                                   enc: CBOREncoder = CBOREncoder(),
                                                   dec: CBORDecoder = CBORDecoder()) throws -> T {
        let bytes = try enc.encodeBytes(value)
        return try dec.decode(T.self, from: bytes)
    }

    private func assertDecodes<T: Decodable>(_ type: T.Type, from bytes: [UInt8],
                                             _ strategy: CBORDecoder.DateDecodingStrategy = .tag0) throws -> T {
        try CBORDecoder(dateDecodingStrategy: strategy).decode(type, from: bytes)
    }

    // MARK: - Each supported type

    func testSimpleStructRoundTrip() throws {
        let v = Simple(name: "alice", count: -42, ratio: 3.5, flag: true)
        XCTAssertEqual(try roundTrip(v), v)
    }

    func testOptionalRoundTrip() throws {
        let v = WithOptional(present: 7, absent: nil)
        XCTAssertEqual(try roundTrip(v), v)
        // All-nil optionals must also survive.
        let empty = WithOptional(present: nil, absent: nil)
        XCTAssertEqual(try roundTrip(empty), empty)
    }

    func testArrayRoundTrip() throws {
        let v = WithArray(items: [1, 2, 3], names: ["a", "b"])
        XCTAssertEqual(try roundTrip(v), v)
    }

    func testDictionaryRoundTrip() throws {
        let v = WithDict(byName: ["x": 1, "y": 2], byInt: [10: "ten", 20: "twenty"])
        XCTAssertEqual(try roundTrip(v), v)
    }

    func testDataRoundTrip() throws {
        let blob = Data([0x00, 0x01, 0x02, 0xff, 0xfe])
        let v = WithData(blob: blob)
        XCTAssertEqual(try roundTrip(v), v)
    }

    func testDecimalRoundTrip() throws {
        for price in [Decimal(string: "1.25")!, Decimal(string: "-0.001")!,
                      Decimal(string: "123456789.000001")!, Decimal(string: "0")!] {
            let v = WithDecimal(price: price)
            XCTAssertEqual(try roundTrip(v), v)
        }
    }

    func testDateStrategies() throws {
        let when = Date(timeIntervalSince1970: 1_700_000_000)
        let v = WithDate(when: when)
        let encStrategies: [CBOREncoder.DateEncodingStrategy] = [.tag0, .tag1, .plain]
        let decStrategies: [CBORDecoder.DateDecodingStrategy] = [.tag0, .tag1, .plain]
        for (encS, decS) in zip(encStrategies, decStrategies) {
            let enc = CBOREncoder(dateEncodingStrategy: encS)
            let dec = CBORDecoder(dateDecodingStrategy: decS)
            let back = try roundTrip(v, enc: enc, dec: dec)
            XCTAssertEqual(back.when.timeIntervalSince1970, when.timeIntervalSince1970,
                           accuracy: 0.001, "strategy \(encS)")
        }
    }

    func testSimpleEnumRoundTrip() throws {
        XCTAssertEqual(try roundTrip(SimpleEnum.alpha), .alpha)
        XCTAssertEqual(try roundTrip(SimpleEnum.beta), .beta)
    }

    func testAssociatedEnumRoundTrip() throws {
        XCTAssertEqual(try roundTrip(Associated.none), .none)
        XCTAssertEqual(try roundTrip(Associated.some(5)), .some(5))
        XCTAssertEqual(try roundTrip(Associated.pair("hi", 1.5)), .pair("hi", 1.5))
    }

    func testNestedModelRoundTrip() throws {
        let v = Nested(id: 9,
                       inner: Simple(name: "bob", count: 3, ratio: 0.25, flag: false),
                       tags: ["t1", "t2"])
        XCTAssertEqual(try roundTrip(v), v)
    }

    // MARK: - Both key strategies

    func testNestedModelRoundTripByIntegerCodingKeys() throws {
        let v = IntKeyed(one: "hello", two: 1234)
        let enc = CBOREncoder(keyStrategy: .byIntegerCodingKeys)
        let dec = CBORDecoder(keyStrategy: .byIntegerCodingKeys)
        XCTAssertEqual(try roundTrip(v, enc: enc, dec: dec), v)
    }

    /// M6 Done-when: a nested model round-trips in both key strategies.
    func testNestedModelRoundTripInBothKeyStrategies() throws {
        let v = NestedIntKeyed(id: 7,
                               inner: IntKeyed(one: "nested", two: 99),
                               tags: ["a", "b", "c"])
        // By name (integer raw values rendered as text keys).
        let byName = CBOREncoder(keyStrategy: .byName)
        let byNameDec = CBORDecoder(keyStrategy: .byName)
        XCTAssertEqual(try roundTrip(v, enc: byName, dec: byNameDec), v)
        // By integer coding keys.
        let byInt = CBOREncoder(keyStrategy: .byIntegerCodingKeys)
        let byIntDec = CBORDecoder(keyStrategy: .byIntegerCodingKeys)
        XCTAssertEqual(try roundTrip(v, enc: byInt, dec: byIntDec), v)
    }

    func testKeyStrategyProducesDifferentKeys() throws {
        let v = IntKeyed(one: "a", two: 2)
        let byName = try CBOREncoder(keyStrategy: .byName).encodeBytes(v)
        let byInt = try CBOREncoder(keyStrategy: .byIntegerCodingKeys).encodeBytes(v)
        // The two encodings must differ (text keys vs integer keys).
        XCTAssertNotEqual(byName, byInt)
        // Each decodes back with its matching strategy.
        XCTAssertEqual(try CBORDecoder(keyStrategy: .byName).decode(IntKeyed.self, from: byName), v)
        XCTAssertEqual(try CBORDecoder(keyStrategy: .byIntegerCodingKeys).decode(IntKeyed.self, from: byInt), v)
    }

    // MARK: - Each error

    private func assertKind<T>(_ expr: @autoclosure () throws -> T,
                               _ expected: CBORCodableError.Kind) throws {
        do {
            _ = try expr()
            XCTFail("expected error \(expected), but no error was thrown")
        } catch let e as CBORCodableError {
            XCTAssertEqual(e.kind, expected)
        } catch {
            XCTFail("expected CBORCodableError, got \(error)")
        }
    }

    func testTypeMismatchError() throws {
        // A map where a scalar is expected.
        let bytes = try CBOREncoder().encodeBytes(Simple(name: "a", count: 1, ratio: 1, flag: true))
        try assertKind(CBORDecoder().decode(Int.self, from: bytes), .typeMismatch("Int"))
    }

    func testValueNotFoundError() throws {
        struct Need: Codable { var missing: Int }
        let bytes = try CBOREncoder().encodeBytes(Simple(name: "a", count: 1, ratio: 1, flag: true))
        try assertKind(CBORDecoder().decode(Need.self, from: bytes), .valueNotFound)
    }

    func testInvalidDateError() throws {
        // A plain integer is not a valid tag-0 date.
        let bytes = try CBOREncoder().encodeBytes(42)
        try assertKind(CBORDecoder(dateDecodingStrategy: .tag0).decode(Date.self, from: bytes),
                       .invalidDate)
    }

    func testInvalidDecimalError() throws {
        // A plain integer is not a valid tag-4 decimal fraction.
        let bytes = try CBOREncoder().encodeBytes(42)
        try assertKind(CBORDecoder().decode(Decimal.self, from: bytes), .invalidDecimal)
    }

    func testDecimalTooLargeError() throws {
        // A significand with more than 20 digits cannot fit in 64 bits.
        let huge = Decimal(string: "123456789012345678901234567890")!
        try assertKind(CBOREncoder().encodeBytes(WithDecimal(price: huge)), .decimalTooLarge)
    }

    func testInvalidDataError() throws {
        // A text string is not a valid byte string.
        let bytes = try CBOREncoder().encodeBytes("hello")
        try assertKind(CBORDecoder().decode(Data.self, from: bytes), .invalidData)
    }
}

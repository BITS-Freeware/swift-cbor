import Foundation
import XCTest
@testable import CBOR

/// What Swift asks of a coder, and what RFC 8949 asks of dates and decimals.
final class CodableRulesTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ hex: String, _ decoder: CBORDecoder = CBORDecoder()) throws -> T {
        try decoder.decode(type, from: VectorHarness.hexToBytes(hex))
    }

    private func hex<T: Encodable>(_ value: T, _ encoder: CBOREncoder = CBOREncoder()) throws -> String {
        VectorHarness.bytesToHex(try encoder.encodeBytes(value))
    }

    // MARK: - Dates

    func testTopLevelValuesUseTheStrategies() throws {
        let date = Date(timeIntervalSince1970: 1_363_896_240)
        XCTAssertEqual(try hex(date), "c07818323031332d30332d32315432303a30343a30302e3030305a")
        XCTAssertEqual(try hex(date, CBOREncoder(dateEncodingStrategy: .tag1)), "c1fb41d452d9ec000000")
        XCTAssertEqual(try decode(Date.self, "c11a514b67b0", CBORDecoder(dateDecodingStrategy: .tag1)), date)
        XCTAssertEqual(try CBORDecoder().decode(Date.self, from: CBOREncoder().encode(date)), date)
        XCTAssertEqual(try hex(Data([1, 2])), "420102")
        XCTAssertEqual(try hex(Decimal(5)), "c4820005")
    }

    func testReadsEveryRFC3339Date() throws {
        // The example of RFC 8949 Appendix A.
        XCTAssertEqual(try decode(Date.self, "c074323031332d30332d32315432303a30343a30305a"), Date(timeIntervalSince1970: 1_363_896_240))
        let cases: [(String, Double)] = [
            ("1970-01-01T00:00:00Z", 0), ("1970-01-01t00:00:00.5z", 0.5), ("1969-12-31T23:59:59.75+00:00", -0.25),
            ("1990-12-31T15:59:60-08:00", 662_688_000), ("2000-02-29T12:00:00+05:30", 951_805_800),
            ("0000-01-01T00:00:00Z", -62_167_219_200), ("9999-12-31T23:59:59Z", 253_402_300_799),
            ("1500-03-01T00:00:00Z", -14_826_672_000), ("2026-01-01T00:00:00.1234567Z", 1_767_225_600.1234567),
        ]
        for (text, seconds) in cases {
            let date = try XCTUnwrap(DateText.read(text), text)
            XCTAssertEqual(date.timeIntervalSince1970, seconds, accuracy: 1e-6, text)
        }
        for text in ["", "2013-03-21", "2013-03-21T20:04:00", "2013-03-21 20:04:00Z", "2013-02-29T00:00:00Z", "1900-02-29T00:00:00Z",
                     "2013-13-01T00:00:00Z", "2013-00-01T00:00:00Z", "2013-01-00T00:00:00Z", "2013-01-01T24:00:00Z", "2013-01-01T00:60:00Z",
                     "2013-01-01T00:00:61Z", "2013-01-01T00:00:00.Z", "2013-01-01T00:00:00+0100", "2013-01-01T00:00:00+24:00",
                     "+013-01-01T00:00:00Z", "2013-01-01T00:00:00Z ", "٢٠١٣-01-01T00:00:00Z"] {
            XCTAssertNil(DateText.read(text), text)
        }
    }

    func testDatesComeBackExactly() throws {
        var rng = SeededRNG(seed: 7)
        for i in 0..<2000 {
            let seconds = Double(rng.below(4_000_000_000)) - 2_000_000_000 + Double(rng.below(1_000_000_000)) / [1, 1e3, 1e6, 1e9][i % 4]
            let date = Date(timeIntervalSinceReferenceDate: i % 4 == 0 ? seconds.rounded() : seconds)
            let text = try XCTUnwrap(DateText.write(date))
            XCTAssertEqual(DateText.read(text)?.timeIntervalSinceReferenceDate ?? 0, date.timeIntervalSinceReferenceDate, accuracy: 1e-9, text)
        }
        XCTAssertEqual(DateText.write(Date(timeIntervalSince1970: -14_826_672_000)), "1500-03-01T00:00:00.000Z")
        XCTAssertEqual(DateText.write(Date(timeIntervalSince1970: -0.001)), "1969-12-31T23:59:59.999Z")
        // Days across four centuries and more, one after the other.
        for day in stride(from: -720_000, through: 2_900_000, by: 997) {
            let date = Date(timeIntervalSince1970: Double(day) * 86_400)
            guard let text = DateText.write(date) else { continue }
            XCTAssertEqual(DateText.read(text), date, text)
        }
    }

    func testDatesWithoutTextAreRefused() {
        for seconds in [253_402_300_800, -62_167_219_201, 1e300, .infinity, .nan] {
            XCTAssertThrowsError(try CBOREncoder().encode(["a": Date(timeIntervalSince1970: seconds)])) {
                XCTAssertEqual(($0 as? CBORCodableError)?.kind, .invalidDate)
                XCTAssertEqual(($0 as? CBORCodableError)?.codingPath, ["a"])
            }
        }
    }

    // MARK: - Decimals

    func testDecimalsOfEverySizeComeBackExactly() throws {
        for text in ["0", "1", "-1", "100", "1.50", "-0.001", "18446744073709551615", "18446744073709551616", "-18446744073709551616",
                     "-18446744073709551617", "12345678901234567890.123456789012345678", "340282366920938463463374607431768211455",
                     "-340282366920938463463374607431768211455", "1e100", "-1.5e127", "1e-120", "99999999999999999999999999999999999999"] {
            let decimal = try XCTUnwrap(Decimal(string: text), text)
            let bytes = try CBOREncoder().encodeBytes([decimal])
            XCTAssertEqual(try CBORDecoder().decode([Decimal].self, from: bytes), [decimal], text)
        }
        XCTAssertEqual(try hex(XCTUnwrap(Decimal(string: "18446744073709551616.5"))), "c48220c2490a0000000000000005")
        XCTAssertThrowsError(try CBOREncoder().encode(Decimal.nan)) { XCTAssertEqual(($0 as? CBORCodableError)?.kind, .invalidDecimal) }
    }

    func testDecimalsFromOtherWriters() throws {
        // Integers, bignums with leading zeros, and exponents that only fit
        // after zeros move between the exponent and the mantissa.
        XCTAssertEqual(try decode(Decimal.self, "1903e8"), 1000)
        XCTAssertEqual(try decode(Decimal.self, "3903e7"), -1000)
        XCTAssertEqual(try decode(Decimal.self, "c24a00010000000000000000"), Decimal(string: "18446744073709551616"))
        XCTAssertEqual(try decode(Decimal.self, "c349010000000000000000"), Decimal(string: "-18446744073709551617"))
        XCTAssertEqual(try decode(Decimal.self, "c482188201"), Decimal(string: "1000e127"))
        XCTAssertEqual(try decode(Decimal.self, "c4823880190384"), Decimal(string: "9e-127"))
        XCTAssertEqual(try decode(Decimal.self, "c4821903e800"), 0)
        for bad in ["c4821903e801", "c4823903e801", "c482c2410101", "c48101", "c482f93c0001", "c2510100000000000000000000000000000000",
                    "f93c00", "6131", "c48200f93c00"] {
            XCTAssertThrowsError(try decode(Decimal.self, bad), bad) { XCTAssertEqual(($0 as? CBORCodableError)?.kind, .invalidDecimal, bad) }
        }
    }

    // MARK: - Containers

    private class Animal: Codable {
        var name = "a"
        init() {}
    }
    private final class Dog: Animal {
        var tricks = 0
        private enum Keys: CodingKey { case tricks }
        override init() { super.init() }
        required init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            tricks = try container.decode(Int.self, forKey: .tricks)
            try super.init(from: container.superDecoder())
        }
        override func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: Keys.self)
            try container.encode(tricks, forKey: .tricks)
            try super.encode(to: container.superEncoder())
        }
    }

    func testSuperClassRoundTrips() throws {
        let dog = Dog()
        (dog.name, dog.tricks) = ("alice", 3)
        for strategy in [true, false] {
            let encoder = CBOREncoder(keyStrategy: strategy ? .byName : .byIntegerCodingKeys)
            XCTAssertEqual(try CBORDiagnostic.write(CBORValueDecoder().decode(encoder.encodeBytes(dog)).value), #"{"tricks": 3, "super": {"name": "alice"}}"#)
            let back = try CBORDecoder(keyStrategy: strategy ? .byName : .byIntegerCodingKeys).decode(Dog.self, from: encoder.encodeBytes(dog))
            XCTAssertEqual([back.name, String(back.tricks)], ["alice", "3"])
        }
    }

    private struct Row: Codable, Equatable {
        var a: Int?
        var b: String?
        init(a: Int?, b: String?) { (self.a, self.b) = (a, b) }
        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            a = try container.decodeIfPresent(Int.self)
            b = try container.decodeIfPresent(String.self)
        }
        func encode(to encoder: Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(a)
            try container.encode(b)
        }
    }

    func testDecodeNilMovesOnOnlyForNil() throws {
        for row in [Row(a: 1, b: "x"), Row(a: nil, b: "x"), Row(a: 1, b: nil), Row(a: nil, b: nil)] {
            XCTAssertEqual(try CBORDecoder().decode(Row.self, from: CBOREncoder().encode(row)), row)
        }
        XCTAssertEqual(try decode([Int?].self, "8301f6f7"), [1, nil, nil])
    }

    func testAFailedDecodeDoesNotMoveOn() throws {
        struct Either: Decodable {
            let text: String
            init(from decoder: Decoder) throws {
                var container = try decoder.unkeyedContainer()
                if let number = try? container.decode(Int.self) { text = String(number) } else { text = try container.decode(String.self) }
                guard container.currentIndex == 1, container.isAtEnd else { throw CancellationError() }
            }
        }
        XCTAssertEqual(try decode([Either].self, "828101816178").map(\.text), ["1", "x"])
    }

    func testDictionaryKeysKeepTheirText() throws {
        let dictionary = ["007": 1, "7": 2, "+7": 3, "a": 4]
        for encoder in [CBOREncoder(), CBOREncoder(keyStrategy: .byIntegerCodingKeys)] {
            let decoder = CBORDecoder(keyStrategy: encoder.keyStrategy == .byName ? .byName : .byIntegerCodingKeys)
            XCTAssertEqual(try decoder.decode([String: Int].self, from: encoder.encode(dictionary)), dictionary)
        }
    }

    func testIntegerKeysAreReadFromIntegersAndText() throws {
        for decoder in [CBORDecoder(), CBORDecoder(keyStrategy: .byIntegerCodingKeys)] {
            XCTAssertEqual(try decode([Int: String].self, "a2016161206162", decoder), [1: "a", -1: "b"])
            XCTAssertEqual(try decode([Int: String].self, "a161316161", decoder), [1: "a"])
        }
    }

    func testAKeyEncodedTwiceCountsOnce() throws {
        struct Twice: Encodable {
            enum Keys: CodingKey { case a, b }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: Keys.self)
                try container.encode(1, forKey: .a)
                try container.encode(2, forKey: .b)
                try container.encode(3, forKey: .a)
            }
        }
        XCTAssertEqual(try hex(Twice()), "a2616103616202")
    }

    func testDeterministicCodableOutput() throws {
        let numbers = Dictionary(uniqueKeysWithValues: (0..<50).map { ("key \($0)", $0) })
        let bytes = try CBOREncoder(mode: .deterministic).encodeBytes(numbers)
        let value = try CBORValueDecoder().decode(bytes).value
        XCTAssertEqual(try CBORValueEncoder(mode: .deterministic).encode(value), bytes)
        XCTAssertEqual(try CBORDecoder().decode([String: Int].self, from: bytes), numbers)
    }

    func testErrorsNameTheirPlace() throws {
        struct Item: Codable { var when: Date?, count: Int8? }
        // {"list": [{}, {"count": 300}]} and {"list": [{"when": 1}]}
        for (hex, path) in [("a1646c69737482a0a165636f756e7419012c", ["list", "1", "count"]), ("a1646c69737481a1647768656e01", ["list", "0", "when"])] {
            XCTAssertThrowsError(try decode([String: [Item]].self, hex)) { XCTAssertEqual(($0 as? CBORCodableError)?.codingPath, path) }
        }
    }

    func testFloatsKeepTheirRange() throws {
        XCTAssertThrowsError(try decode(Float.self, "fb7e37e43c8800759c"))
        XCTAssertEqual(try decode(Float.self, "f97c00"), .infinity)
        XCTAssertEqual(try hex(Float(0.1)), "fa3dcccccd")
    }

    func testSelfDescribedAndTrailingBytes() throws {
        XCTAssertEqual(try decode([Int].self, "d9d9f7820102"), [1, 2])
        XCTAssertThrowsError(try decode(Int.self, "0102")) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .trailingBytes)
            XCTAssertEqual(($0 as? CBORDecodingError)?.offset, 1)
        }
        XCTAssertNil(CBORTags.encodedCBOR(from: .tag(24, .bytes([1, 2]))))
    }
}

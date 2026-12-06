import XCTest
@testable import CBOR

final class TagTests: XCTestCase {
    // MARK: - Tag 0: date/time string

    func testDateTime() {
        let v = Tags.dateTime("2013-03-21T20:04:00Z")
        XCTAssertEqual(v, .tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertEqual(Tags.dateTime(from: v), "2013-03-21T20:04:00Z")
        // Not a tag 0.
        XCTAssertNil(Tags.dateTime(from: .text("2013-03-21T20:04:00Z")))
        XCTAssertNil(Tags.dateTime(from: .tag(1, .text("x"))))
    }

    // MARK: - Tag 1: epoch time

    func testEpoch() {
        let v = Tags.epoch(1363896240.5)
        XCTAssertEqual(v, .tag(1, .double(1363896240.5)))
        XCTAssertEqual(Tags.epoch(from: v), 1363896240.5)
        // Integer seconds.
        let w = Tags.epoch(0)
        XCTAssertEqual(Tags.epoch(from: w), 0.0)
        // Not a tag 1.
        XCTAssertNil(Tags.epoch(from: .double(1.0)))
        // Non-number content.
        XCTAssertNil(Tags.epoch(from: .tag(1, .text("x"))))
    }

    // MARK: - Tags 2, 3: bignums

    func testBignumPositive() {
        // 2^64 = 18446744073709551616, which does not fit in UInt64.
        // Big-endian: 0x01 followed by 8 zero bytes.
        let magnitude: [UInt8] = [0x01, 0, 0, 0, 0, 0, 0, 0, 0]
        let v = Tags.bignumPositive(magnitude)
        XCTAssertEqual(v, .tag(2, .bytes(magnitude)))
        XCTAssertEqual(Tags.bignumPositive(from: v), magnitude)
        // Not a tag 2.
        XCTAssertNil(Tags.bignumPositive(from: .bytes(magnitude)))
        XCTAssertNil(Tags.bignumPositive(from: .tag(3, .bytes(magnitude))))
    }

    func testBignumNegative() {
        // -(2^64 + 1) = the M2 vector c349010000000000000000.
        // Magnitude 2^64 + 1 = 0x010000000000000001.
        let magnitude: [UInt8] = [0x01, 0, 0, 0, 0, 0, 0, 0, 0x01]
        let v = Tags.bignumNegative(magnitude)
        XCTAssertEqual(v, .tag(3, .bytes(magnitude)))
        XCTAssertEqual(Tags.bignumNegative(from: v), magnitude)
        XCTAssertNil(Tags.bignumNegative(from: .bytes(magnitude)))
        XCTAssertNil(Tags.bignumNegative(from: .tag(2, .bytes(magnitude))))
    }

    // MARK: - Tags 4, 5: decimal fraction and bigfloat

    func testDecimalFraction() {
        // 1.2345 = 12345 * 10^-4.
        let v = Tags.decimalFraction(.uint(12345), -4)
        XCTAssertEqual(v, .tag(4, .array([.uint(12345), .negint(3)])))
        let p = Tags.decimalFraction(from: v)
        XCTAssertEqual(p?.numerator, .uint(12345))
        XCTAssertEqual(p?.exponent, -4)
        // Not a tag 4.
        XCTAssertNil(Tags.decimalFraction(from: .array([.uint(1), .uint(0)])))
        // Wrong arity.
        XCTAssertNil(Tags.decimalFraction(from: .tag(4, .array([.uint(1)]))))
    }

    func testBigfloat() {
        // 1.5 * 2^10 = 1536.
        let v = Tags.bigfloat(.double(1.5), 10)
        XCTAssertEqual(v, .tag(5, .array([.double(1.5), .uint(10)])))
        let p = Tags.bigfloat(from: v)
        XCTAssertEqual(p?.mantissa, .double(1.5))
        XCTAssertEqual(p?.exponent, 10)
        XCTAssertNil(Tags.bigfloat(from: .array([.double(1.5), .uint(10)])))
    }

    // MARK: - Tags 21, 22, 23: expected encodings

    func testExpectedBytes() {
        let v = Tags.expectedBytes([0x01, 0x02])
        XCTAssertEqual(v, .tag(21, .bytes([0x01, 0x02])))
        XCTAssertEqual(Tags.expectedBytes(from: v), [0x01, 0x02])
        XCTAssertNil(Tags.expectedBytes(from: .bytes([0x01, 0x02])))
    }

    func testExpectedText() {
        let v = Tags.expectedText("hello")
        XCTAssertEqual(v, .tag(22, .text("hello")))
        XCTAssertEqual(Tags.expectedText(from: v), "hello")
        XCTAssertNil(Tags.expectedText(from: .text("hello")))
    }

    func testExpectedArray() {
        let v = Tags.expectedArray([.uint(1), .uint(2)])
        XCTAssertEqual(v, .tag(23, .array([.uint(1), .uint(2)])))
        XCTAssertEqual(Tags.expectedArray(from: v), [.uint(1), .uint(2)])
        XCTAssertNil(Tags.expectedArray(from: .array([.uint(1), .uint(2)])))
    }

    // MARK: - Tag 24: encoded CBOR

    func testEncodedCBOR() {
        let inner = Value.array([.uint(1), .text("two"), .trueValue])
        let v = Tags.encodedCBOR(inner)
        // The content is the preferred encoding of `inner`.
        let expectedBytes = try! CBORValueEncoder().encode(inner)
        XCTAssertEqual(v, .tag(24, .bytes(expectedBytes)))
        XCTAssertEqual(Tags.encodedCBOR(from: v), inner)
        // Not a tag 24.
        XCTAssertNil(Tags.encodedCBOR(from: .bytes(expectedBytes)))
        XCTAssertEqual(try Tags.encodedCBORChecked(inner), v)
    }

    func testEncodedCBOROfUnencodableValueNeverWritesEmptyBytes() {
        var deep = Value.uint(0)
        for _ in 0..<300 { deep = .array([deep]) }
        for bad in [Value.simple(24), .array([.simple(31)]), deep] {
            XCTAssertThrowsError(try Tags.encodedCBORChecked(bad))
            let v = Tags.encodedCBOR(bad)
            XCTAssertNotEqual(v, .tag(24, .bytes([])))
            XCTAssertNil(Tags.encodedCBOR(from: v))
            XCTAssertThrowsError(try CBORValueEncoder().encode(v))
        }
    }

    // MARK: - Tag 32: URI

    func testURI() {
        let v = Tags.uri("https://example.com")
        XCTAssertEqual(v, .tag(32, .text("https://example.com")))
        XCTAssertEqual(Tags.uri(from: v), "https://example.com")
        XCTAssertNil(Tags.uri(from: .text("https://example.com")))
    }

    // MARK: - Tags 33, 34: base64url / base64

    func testBase64url() {
        let v = Tags.base64url("aGVsbG8=")
        XCTAssertEqual(v, .tag(33, .text("aGVsbG8=")))
        XCTAssertEqual(Tags.base64url(from: v), "aGVsbG8=")
        XCTAssertNil(Tags.base64url(from: .text("aGVsbG8=")))
    }

    func testBase64() {
        let v = Tags.base64("aGVsbG8=")
        XCTAssertEqual(v, .tag(34, .text("aGVsbG8=")))
        XCTAssertEqual(Tags.base64(from: v), "aGVsbG8=")
        XCTAssertNil(Tags.base64(from: .text("aGVsbG8=")))
    }

    // MARK: - Tag 55799: self-described CBOR

    func testSelfDescribed() {
        let inner = Value.array([.uint(1)])
        let v = Tags.selfDescribed(inner)
        XCTAssertEqual(v, .tag(55799, inner))
        XCTAssertEqual(Tags.selfDescribed(from: v), inner)
        XCTAssertNil(Tags.selfDescribed(from: inner))
    }

    // MARK: - Round-trip through encode/decode

    func testTagsRoundTripThroughEncoder() throws {
        let values: [Value] = [
            Tags.dateTime("2013-03-21T20:04:00Z"),
            Tags.epoch(1363896240.5),
            Tags.bignumPositive([0x01, 0, 0, 0, 0, 0, 0, 0, 0]),
            Tags.bignumNegative([0x01, 0, 0, 0, 0, 0, 0, 0, 0x01]),
            Tags.decimalFraction(.uint(12345), -4),
            Tags.bigfloat(.double(1.5), 10),
            Tags.expectedBytes([0x01]),
            Tags.expectedText("hi"),
            Tags.expectedArray([.uint(1)]),
            Tags.encodedCBOR(.uint(42)),
            Tags.uri("https://example.com"),
            Tags.base64url("aGVsbG8="),
            Tags.base64("aGVsbG8="),
            Tags.selfDescribed(.uint(7)),
        ]
        let enc = CBORValueEncoder()
        let dec = CBORValueDecoder()
        for v in values {
            let bytes = try enc.encode(v)
            let (back, _) = try dec.decode(bytes)
            XCTAssertEqual(back, v, "round-trip failed for \(v)")
        }
    }

    // MARK: - Unknown tags pass through untouched

    func testUnknownTagPassesThrough() throws {
        // A tag number with no helper (e.g. 99999) is just a .tag value.
        let v = Value.tag(99999, .uint(1))
        let bytes = try CBORValueEncoder().encode(v)
        let (back, _) = try CBORValueDecoder().decode(bytes)
        XCTAssertEqual(back, v)
        // None of the extractors claim it.
        XCTAssertNil(Tags.dateTime(from: v))
        XCTAssertNil(Tags.epoch(from: v))
        XCTAssertNil(Tags.bignumPositive(from: v))
        XCTAssertNil(Tags.uri(from: v))
    }
}

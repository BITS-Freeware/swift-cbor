import XCTest
@testable import CBOR

final class TagTests: XCTestCase {
    // MARK: - Tag 0: date/time string

    func testDateTime() {
        let v = CBORTags.dateTime("2013-03-21T20:04:00Z")
        XCTAssertEqual(v, .tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertEqual(CBORTags.dateTime(from: v), "2013-03-21T20:04:00Z")
        // Not a tag 0.
        XCTAssertNil(CBORTags.dateTime(from: .text("2013-03-21T20:04:00Z")))
        XCTAssertNil(CBORTags.dateTime(from: .tag(1, .text("x"))))
    }

    // MARK: - Tag 1: epoch time

    func testEpoch() {
        let v = CBORTags.epoch(1363896240.5)
        XCTAssertEqual(v, .tag(1, .double(1363896240.5)))
        XCTAssertEqual(CBORTags.epoch(from: v), 1363896240.5)
        // Integer seconds.
        let w = CBORTags.epoch(0)
        XCTAssertEqual(CBORTags.epoch(from: w), 0.0)
        // Not a tag 1.
        XCTAssertNil(CBORTags.epoch(from: .double(1.0)))
        // Non-number content.
        XCTAssertNil(CBORTags.epoch(from: .tag(1, .text("x"))))
    }

    // MARK: - Tags 2, 3: bignums

    func testBignumPositive() {
        // 2^64 = 18446744073709551616, which does not fit in UInt64.
        // Big-endian: 0x01 followed by 8 zero bytes.
        let magnitude: [UInt8] = [0x01, 0, 0, 0, 0, 0, 0, 0, 0]
        let v = CBORTags.bignumPositive(magnitude)
        XCTAssertEqual(v, .tag(2, .bytes(magnitude)))
        XCTAssertEqual(CBORTags.bignumPositive(from: v), magnitude)
        // Not a tag 2.
        XCTAssertNil(CBORTags.bignumPositive(from: .bytes(magnitude)))
        XCTAssertNil(CBORTags.bignumPositive(from: .tag(3, .bytes(magnitude))))
    }

    func testBignumNegative() {
        // -(2^64 + 1) = the M2 vector c349010000000000000000.
        // Magnitude 2^64 + 1 = 0x010000000000000001.
        let magnitude: [UInt8] = [0x01, 0, 0, 0, 0, 0, 0, 0, 0x01]
        let v = CBORTags.bignumNegative(magnitude)
        XCTAssertEqual(v, .tag(3, .bytes(magnitude)))
        XCTAssertEqual(CBORTags.bignumNegative(from: v), magnitude)
        XCTAssertNil(CBORTags.bignumNegative(from: .bytes(magnitude)))
        XCTAssertNil(CBORTags.bignumNegative(from: .tag(2, .bytes(magnitude))))
    }

    // MARK: - Tags 4, 5: decimal fraction and bigfloat

    func testDecimalFraction() {
        // 1.2345 = 12345 * 10^-4.
        let v = CBORTags.decimalFraction(.uint(12345), -4)
        XCTAssertEqual(v, .tag(4, .array([.negint(3), .uint(12345)])))
        let p = CBORTags.decimalFraction(from: v)
        XCTAssertEqual(p?.numerator, .uint(12345))
        XCTAssertEqual(p?.exponent, -4)
        // Not a tag 4.
        XCTAssertNil(CBORTags.decimalFraction(from: .array([.uint(1), .uint(0)])))
        // Wrong arity.
        XCTAssertNil(CBORTags.decimalFraction(from: .tag(4, .array([.uint(1)]))))
    }

    func testBigfloat() {
        // 3 * 2^-1 = 1.5, the example of RFC 8949 section 3.4.4.
        let v = CBORTags.bigfloat(.uint(3), -1)
        XCTAssertEqual(try CBORValueEncoder().encode(v), [0xC5, 0x82, 0x20, 0x03])
        let p = CBORTags.bigfloat(from: v)
        XCTAssertEqual(p?.mantissa, .uint(3))
        XCTAssertEqual(p?.exponent, -1)
        XCTAssertNil(CBORTags.bigfloat(from: .array([.negint(0), .uint(3)])))
        // The mantissa is an integer or a bignum.
        XCTAssertNil(CBORTags.bigfloat(from: .tag(5, .array([.uint(1), .double(1.5)]))))
        XCTAssertNotNil(CBORTags.bigfloat(from: CBORTags.bigfloat(CBORTags.bignumPositive([1, 0, 0, 0, 0, 0, 0, 0, 0]), 1)))
    }

    func testDecimalFractionOfTheRFC() throws {
        // 273.15, the example of RFC 8949 section 3.4.4.
        XCTAssertEqual(try CBORValueEncoder().encode(CBORTags.decimalFraction(.uint(27315), -2)), [0xC4, 0x82, 0x21, 0x19, 0x6A, 0xB3])
        XCTAssertEqual(try CBOREncoder().encodeBytes(XCTUnwrap(Decimal(string: "273.15"))), [0xC4, 0x82, 0x21, 0x19, 0x6A, 0xB3])
        XCTAssertEqual(try CBORDecoder().decode(Decimal.self, from: [0xC4, 0x82, 0x21, 0x19, 0x6A, 0xB3]), Decimal(string: "273.15"))
    }

    // MARK: - Tags 21, 22, 23: expected encodings

    func testExpectedLaterEncoding() {
        // The content is any item (RFC 8949 section 3.4.5.2).
        let content = CBORValue.array([.bytes([1, 2]), .text("a")])
        XCTAssertEqual(CBORTags.expectedBase64URL(content), .tag(21, content))
        XCTAssertEqual(CBORTags.expectedBase64(content), .tag(22, content))
        XCTAssertEqual(CBORTags.expectedBase16(content), .tag(23, content))
        XCTAssertEqual(CBORTags.expectedBase64URL(from: .tag(21, content)), content)
        XCTAssertEqual(CBORTags.expectedBase64(from: .tag(22, content)), content)
        XCTAssertEqual(CBORTags.expectedBase16(from: .tag(23, content)), content)
        XCTAssertNil(CBORTags.expectedBase16(from: .tag(22, content)))
        XCTAssertNil(CBORTags.expectedBase16(from: content))
    }

    func testMIMEMessage() {
        XCTAssertEqual(CBORTags.mimeMessage(from: .tag(36, .text("MIME-Version: 1.0"))), "MIME-Version: 1.0")
        XCTAssertEqual(CBORTags.mimeMessage("a"), .tag(36, .text("a")))
    }

    // MARK: - Tag 24: encoded CBOR

    func testEncodedCBOR() {
        let inner = CBORValue.array([.uint(1), .text("two"), .trueValue])
        let v = CBORTags.encodedCBOR(inner)
        // The content is the preferred encoding of `inner`.
        let expectedBytes = try! CBORValueEncoder().encode(inner)
        XCTAssertEqual(v, .tag(24, .bytes(expectedBytes)))
        XCTAssertEqual(CBORTags.encodedCBOR(from: v), inner)
        // Not a tag 24.
        XCTAssertNil(CBORTags.encodedCBOR(from: .bytes(expectedBytes)))
        XCTAssertEqual(try CBORTags.encodedCBORChecked(inner), v)
    }

    func testEncodedCBOROfUnencodableValueNeverWritesEmptyBytes() {
        var deep = CBORValue.uint(0)
        for _ in 0..<300 { deep = .array([deep]) }
        for bad in [CBORValue.simple(24), .array([.simple(31)]), deep] {
            XCTAssertThrowsError(try CBORTags.encodedCBORChecked(bad))
            let v = CBORTags.encodedCBOR(bad)
            XCTAssertNotEqual(v, .tag(24, .bytes([])))
            XCTAssertNil(CBORTags.encodedCBOR(from: v))
            XCTAssertThrowsError(try CBORValueEncoder().encode(v))
        }
    }

    // MARK: - Tag 32: URI

    func testURI() {
        let v = CBORTags.uri("https://example.com")
        XCTAssertEqual(v, .tag(32, .text("https://example.com")))
        XCTAssertEqual(CBORTags.uri(from: v), "https://example.com")
        XCTAssertNil(CBORTags.uri(from: .text("https://example.com")))
    }

    // MARK: - Tags 33, 34: base64url / base64

    func testBase64url() {
        let v = CBORTags.base64url("aGVsbG8=")
        XCTAssertEqual(v, .tag(33, .text("aGVsbG8=")))
        XCTAssertEqual(CBORTags.base64url(from: v), "aGVsbG8=")
        XCTAssertNil(CBORTags.base64url(from: .text("aGVsbG8=")))
    }

    func testBase64() {
        let v = CBORTags.base64("aGVsbG8=")
        XCTAssertEqual(v, .tag(34, .text("aGVsbG8=")))
        XCTAssertEqual(CBORTags.base64(from: v), "aGVsbG8=")
        XCTAssertNil(CBORTags.base64(from: .text("aGVsbG8=")))
    }

    // MARK: - Tag 55799: self-described CBOR

    func testSelfDescribed() {
        let inner = CBORValue.array([.uint(1)])
        let v = CBORTags.selfDescribed(inner)
        XCTAssertEqual(v, .tag(55799, inner))
        XCTAssertEqual(CBORTags.selfDescribed(from: v), inner)
        XCTAssertNil(CBORTags.selfDescribed(from: inner))
    }

    // MARK: - Round-trip through encode/decode

    func testTagsRoundTripThroughEncoder() throws {
        let values: [CBORValue] = [
            CBORTags.dateTime("2013-03-21T20:04:00Z"),
            CBORTags.epoch(1363896240.5),
            CBORTags.bignumPositive([0x01, 0, 0, 0, 0, 0, 0, 0, 0]),
            CBORTags.bignumNegative([0x01, 0, 0, 0, 0, 0, 0, 0, 0x01]),
            CBORTags.decimalFraction(.uint(12345), -4),
            CBORTags.bigfloat(.double(1.5), 10),
            CBORTags.expectedBase64URL(.bytes([0x01])),
            CBORTags.expectedBase64(.bytes([0x02])),
            CBORTags.expectedBase16(.array([.bytes([0x03])])),
            CBORTags.encodedCBOR(.uint(42)),
            CBORTags.uri("https://example.com"),
            CBORTags.base64url("aGVsbG8="),
            CBORTags.base64("aGVsbG8="),
            CBORTags.selfDescribed(.uint(7)),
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
        let v = CBORValue.tag(99999, .uint(1))
        let bytes = try CBORValueEncoder().encode(v)
        let (back, _) = try CBORValueDecoder().decode(bytes)
        XCTAssertEqual(back, v)
        // None of the extractors claim it.
        XCTAssertNil(CBORTags.dateTime(from: v))
        XCTAssertNil(CBORTags.epoch(from: v))
        XCTAssertNil(CBORTags.bignumPositive(from: v))
        XCTAssertNil(CBORTags.uri(from: v))
    }
}

import XCTest
@testable import CBOR

/// Unit tests for the CBOR decoder, covering the RFC 8949 major types,
/// indefinite-length forms, and every error condition.
final class DecoderTests: XCTestCase {

    private let decoder = CBORValueDecoder()

    private func decode(_ hex: String) throws -> (value: CBORValue, end: Int) {
        let bytes = VectorHarness.hexToBytes(hex)
        return try decoder.decode(bytes)
    }

    // MARK: - Unsigned integers

    func testUIntDirect() throws {
        XCTAssertEqual(try decode("00").value, .uint(0))
        XCTAssertEqual(try decode("17").value, .uint(23))
    }

    func testUIntOneByte() throws {
        XCTAssertEqual(try decode("1818").value, .uint(24))
        XCTAssertEqual(try decode("1864").value, .uint(100))
        XCTAssertEqual(try decode("18ff").value, .uint(255))
    }

    func testUIntTwoBytes() throws {
        XCTAssertEqual(try decode("1903e8").value, .uint(1000))
        XCTAssertEqual(try decode("19ffff").value, .uint(65535))
    }

    func testUIntFourBytes() throws {
        XCTAssertEqual(try decode("1a000f4240").value, .uint(1_000_000))
        XCTAssertEqual(try decode("1a00010000").value, .uint(65_536))
        XCTAssertEqual(try decode("1affffffff").value, .uint(4_294_967_295))
    }

    func testUIntEightBytes() throws {
        XCTAssertEqual(try decode("1b000000e8d4a51000").value, .uint(1_000_000_000_000))
        XCTAssertEqual(try decode("1bffffffffffffffff").value, .uint(UInt64.max))
    }

    // MARK: - Negative integers

    func testNegInt() throws {
        XCTAssertEqual(try decode("20").value, .negint(0))
        XCTAssertEqual(try decode("29").value, .negint(9))
        XCTAssertEqual(try decode("3863").value, .negint(99))
        XCTAssertEqual(try decode("3903e7").value, .negint(999))
        XCTAssertEqual(try decode("3bffffffffffffffff").value, .negint(UInt64.max))
    }

    // MARK: - Byte strings

    func testByteStrings() throws {
        XCTAssertEqual(try decode("40").value, .bytes([]))
        XCTAssertEqual(try decode("41ff").value, .bytes([0xff]))
        XCTAssertEqual(try decode("4401020304").value, .bytes([1, 2, 3, 4]))
        XCTAssertEqual(try decode("580401020304").value, .bytes([1, 2, 3, 4]))
    }

    func testIndefiniteByteString() throws {
        // 5f 42 01 02 42 03 04 ff  ->  h'01020304'
        XCTAssertEqual(try decode("5f420102420304ff").value, .bytes([1, 2, 3, 4]))
    }

    // MARK: - Text strings

    func testTextStrings() throws {
        XCTAssertEqual(try decode("60").value, .text(""))
        XCTAssertEqual(try decode("6161").value, .text("a"))
        XCTAssertEqual(try decode("6449455446").value, .text("IETF"))
        XCTAssertEqual(try decode("62225c").value, .text("\"\\"))
        XCTAssertEqual(try decode("62c3bc").value, .text("\u{fc}"))
        XCTAssertEqual(try decode("63e6b0b4").value, .text("\u{6c34}"))
        XCTAssertEqual(try decode("64f0908591").value, .text("\u{10151}"))
    }

    func testIndefiniteTextString() throws {
        // 62 69 65 74 66 66 69 63 69 65 6e 74 65 72 64 6f 6d 61 69 6e 67 66 66  ->  "streaming"
        XCTAssertEqual(try decode("7f657374726561646d696e67ff").value, .text("streaming"))
    }

    // MARK: - Arrays

    func testArrays() throws {
        XCTAssertEqual(try decode("80").value, .array([]))
        XCTAssertEqual(try decode("83010203").value, .array([.uint(1), .uint(2), .uint(3)]))
        XCTAssertEqual(
            try decode("8301820203820405").value,
            .array([.uint(1), .array([.uint(2), .uint(3)]), .array([.uint(4), .uint(5)])])
        )
    }

    func testIndefiniteArray() throws {
        XCTAssertEqual(try decode("9fff").value, .array([]))
        XCTAssertEqual(
            try decode("9f018202039f0405ffff").value,
            .array([.uint(1), .array([.uint(2), .uint(3)]), .array([.uint(4), .uint(5)])])
        )
    }

    // MARK: - Maps

    func testMaps() throws {
        XCTAssertEqual(try decode("a0").value, .map([]))
        XCTAssertEqual(
            try decode("a26161016162820203").value,
            .map([
                (key: .text("a"), value: .uint(1)),
                (key: .text("b"), value: .array([.uint(2), .uint(3)]))
            ])
        )
    }

    func testIndefiniteMap() throws {
        XCTAssertEqual(
            try decode("bf61610161629f0203ffff").value,
            .map([
                (key: .text("a"), value: .uint(1)),
                (key: .text("b"), value: .array([.uint(2), .uint(3)]))
            ])
        )
    }

    // MARK: - Simple values, floats, bools, null

    func testSimpleValues() throws {
        XCTAssertEqual(try decode("f4").value, .falseValue)
        XCTAssertEqual(try decode("f5").value, .trueValue)
        XCTAssertEqual(try decode("f6").value, .null)
        XCTAssertEqual(try decode("f7").value, .undefined)
    }

    func testHalfFloats() throws {
        XCTAssertEqual(try decode("f90000").value, .half(Float16(0)))
        XCTAssertEqual(try decode("f98000").value, .half(Float16(-0)))
        XCTAssertEqual(try decode("f93c00").value, .half(Float16(1)))
        XCTAssertEqual(try decode("f93e00").value, .half(Float16(1.5)))
        XCTAssertEqual(try decode("f97bff").value, .half(Float16(65504)))
        XCTAssertEqual(try decode("f9c400").value, .half(Float16(-4)))
    }

    func testSingleFloats() throws {
        XCTAssertEqual(try decode("fa47c35000").value, .single(Float32(100000)))
        XCTAssertEqual(try decode("fa7f7fffff").value, .single(Float32.greatestFiniteMagnitude))
    }

    func testDoubleFloats() throws {
        XCTAssertEqual(try decode("fb3ff199999999999a").value, .double(1.1))
        XCTAssertEqual(try decode("fb7e37e43c8800759c").value, .double(1e300))
        XCTAssertEqual(try decode("fbc010666666666666").value, .double(-4.1))
    }

    // MARK: - Cross-precision float equality

    func testFloatCrossPrecisionEquality() throws {
        // 1.0 encoded as half, single and double all decode to equal values.
        let half = try decode("f93c00").value
        let single = try decode("fa3f800000").value
        let double = try decode("fb3ff0000000000000").value
        XCTAssertEqual(half, single)
        XCTAssertEqual(single, double)
        XCTAssertEqual(half, double)
    }

    // MARK: - End offset

    func testEndOffset() throws {
        // Decoding a single item reports the offset just past it.
        let (value, end) = try decode("1818")
        XCTAssertEqual(value, .uint(24))
        XCTAssertEqual(end, 2)
    }

    // MARK: - Error conditions

    func testTruncatedInput() {
        // Empty input.
        XCTAssertThrowsError(try decoder.decode([])) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .truncated)
        }
        // Header declares a 1-byte payload but none is present.
        XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes("18"))) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .truncated)
        }
        // Array with declared count but missing items.
        XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes("8201"))) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .truncated)
        }
        // Indefinite string with no break.
        XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes("7f6161"))) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .truncated)
        }
    }

    func testLengthPastEnd() {
        // Byte string whose declared length runs past the end.
        XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes("440102"))) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .lengthPastEnd)
        }
    }

    func testInvalidUTF8() {
        // A text string containing an invalid UTF-8 byte.
        XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes("61ff"))) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .invalidUTF8)
        }
    }

    func testDepthLimit() {
        // 101 nested definite arrays (each of one element) exceed the default
        // maxDepth of 100; the innermost element is 0.
        let deep = String(repeating: "81", count: 101) + "00"
        let bytes = VectorHarness.hexToBytes(deep)
        XCTAssertThrowsError(try decoder.decode(bytes)) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .depthLimitExceeded)
        }
        // 100 nested arrays are within the limit and decode fine.
        let ok = String(repeating: "81", count: 100) + "00"
        XCTAssertNoThrow(try decoder.decode(VectorHarness.hexToBytes(ok)))
    }

    func testSizeLimit() {
        let small = CBORValueDecoder(limits: .init(maxDepth: 100, maxInputBytes: 4))
        let bytes = VectorHarness.hexToBytes("1bffffffffffffffff") // 9 bytes
        XCTAssertThrowsError(try small.decode(bytes)) {
            XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .sizeLimitExceeded)
        }
    }

    func testReservedAdditionalInfo() {
        // AI values 24, 25, 28, 29, 30 are reserved for integers.
        for hex in ["1c", "1d", "1e", "1f"] {
            XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes(hex))) {
                XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .reservedAdditionalInfo)
            }
        }
    }

    func testSimpleValueNotRepresentable() {
        // Simple value 0 (major 7, AI 0) IS part of the CBOR data model.
        // It decodes to .simple(0).
        let (value, _) = try! decoder.decode(VectorHarness.hexToBytes("e0"))
        XCTAssertEqual(value, .simple(0))
        // Two-byte encodings below 32 are not well-formed (RFC 8949
        // section 3.3; Appendix F.1 lists f8 00, f8 01, f8 18, f8 1f).
        for hex in ["f800", "f801", "f818", "f81f"] {
            XCTAssertThrowsError(try decoder.decode(VectorHarness.hexToBytes(hex))) {
                XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .reservedAdditionalInfo)
            }
        }
    }
}

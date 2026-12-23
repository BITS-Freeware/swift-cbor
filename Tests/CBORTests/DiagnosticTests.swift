import Foundation
import XCTest
@testable import CBOR

/// M4 unit tests: the diagnostic notation writer and reader.
final class DiagnosticTests: XCTestCase {

    // MARK: - Writer

    func testWriterIntegers() {
        XCTAssertEqual(CBORDiagnostic.write(.uint(0)), "0")
        XCTAssertEqual(CBORDiagnostic.write(.uint(23)), "23")
        XCTAssertEqual(CBORDiagnostic.write(.uint(24)), "24")
        XCTAssertEqual(CBORDiagnostic.write(.uint(0xffff)), "65535")
        XCTAssertEqual(CBORDiagnostic.write(.uint(0xffffffff)), "4294967295")
        XCTAssertEqual(CBORDiagnostic.write(.uint(UInt64.max)), "18446744073709551615")
        // negint(n) is -(n + 1).
        XCTAssertEqual(CBORDiagnostic.write(.negint(0)), "-1")
        XCTAssertEqual(CBORDiagnostic.write(.negint(1)), "-2")
        XCTAssertEqual(CBORDiagnostic.write(.negint(23)), "-24")
        XCTAssertEqual(CBORDiagnostic.write(.negint(UInt64.max)), "-18446744073709551616")
    }

    func testWriterBytesAndText() {
        XCTAssertEqual(CBORDiagnostic.write(.bytes([])), "h''")
        XCTAssertEqual(CBORDiagnostic.write(.bytes([0x01, 0x02, 0x03, 0x04])), "h'01020304'")
        XCTAssertEqual(CBORDiagnostic.write(.text("")), "\"\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("IETF")), "\"IETF\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\"b")), "\"a\\\"b\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\\b")), "\"a\\\\b\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\nb")), "\"a\\nb\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\tb")), "\"a\\tb\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\u{08}b")), "\"a\\bb\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\u{0C}b")), "\"a\\fb\"")
        XCTAssertEqual(CBORDiagnostic.write(.text("a\u{01}b")), "\"a\\u0001b\"")
    }

    func testWriterContainers() {
        XCTAssertEqual(CBORDiagnostic.write(.array([])), "[]")
        XCTAssertEqual(CBORDiagnostic.write(.array([.uint(1), .uint(2), .uint(3)])), "[1, 2, 3]")
        XCTAssertEqual(CBORDiagnostic.write(.map([])), "{}")
        XCTAssertEqual(CBORDiagnostic.write(.map([
            (key: .uint(1), value: .uint(2)),
            (key: .uint(3), value: .uint(4))
        ])), "{1: 2, 3: 4}")
        XCTAssertEqual(CBORDiagnostic.write(.map([
            (key: .text("a"), value: .uint(1)),
            (key: .text("b"), value: .array([.uint(2), .uint(3)]))
        ])), "{\"a\": 1, \"b\": [2, 3]}")
    }

    func testWriterTagsAndSimple() {
        XCTAssertEqual(CBORDiagnostic.write(.tag(0, .text("2013-03-21T20:04:00Z"))),
                       "0(\"2013-03-21T20:04:00Z\")")
        XCTAssertEqual(CBORDiagnostic.write(.tag(1, .uint(1363896240))), "1(1363896240)")
        XCTAssertEqual(CBORDiagnostic.write(.tag(23, .bytes([0x01, 0x02, 0x03, 0x04]))),
                       "23(h'01020304')")
        XCTAssertEqual(CBORDiagnostic.write(.simple(16)), "simple(16)")
        XCTAssertEqual(CBORDiagnostic.write(.simple(24)), "simple(24)")
        XCTAssertEqual(CBORDiagnostic.write(.simple(255)), "simple(255)")
    }

    func testWriterKeywords() {
        XCTAssertEqual(CBORDiagnostic.write(.falseValue), "false")
        XCTAssertEqual(CBORDiagnostic.write(.trueValue), "true")
        XCTAssertEqual(CBORDiagnostic.write(.null), "null")
        XCTAssertEqual(CBORDiagnostic.write(.undefined), "undefined")
    }

    func testWriterFloats() {
        XCTAssertEqual(CBORDiagnostic.write(.double(.nan)), "NaN")
        XCTAssertEqual(CBORDiagnostic.write(.double(.infinity)), "Infinity")
        XCTAssertEqual(CBORDiagnostic.write(.double(-.infinity)), "-Infinity")
        XCTAssertEqual(CBORDiagnostic.write(.double(1363896240.5)), "1363896240.5")
        XCTAssertEqual(CBORDiagnostic.write(.half(Float16(1.0))), "1.0")
        XCTAssertEqual(CBORDiagnostic.write(.single(Float32(0.5))), "0.5")
        XCTAssertEqual(CBORDiagnostic.write(.double(0.0)), "0.0")
        XCTAssertEqual(CBORDiagnostic.write(.double(-0.0)), "-0.0")
    }

    // MARK: - Reader

    func testReaderIntegers() throws {
        XCTAssertEqual(try CBORDiagnostic.read("0"), .uint(0))
        XCTAssertEqual(try CBORDiagnostic.read("23"), .uint(23))
        XCTAssertEqual(try CBORDiagnostic.read("24"), .uint(24))
        XCTAssertEqual(try CBORDiagnostic.read("65535"), .uint(0xffff))
        XCTAssertEqual(try CBORDiagnostic.read("4294967295"), .uint(0xffffffff))
        XCTAssertEqual(try CBORDiagnostic.read("18446744073709551615"), .uint(UInt64.max))
        XCTAssertEqual(try CBORDiagnostic.read("-1"), .negint(0))
        XCTAssertEqual(try CBORDiagnostic.read("-2"), .negint(1))
        XCTAssertEqual(try CBORDiagnostic.read("-24"), .negint(23))
        XCTAssertEqual(try CBORDiagnostic.read("-18446744073709551616"), .negint(UInt64.max))
    }

    func testReaderBytesAndText() throws {
        XCTAssertEqual(try CBORDiagnostic.read("h''"), .bytes([]))
        XCTAssertEqual(try CBORDiagnostic.read("h'01020304'"), .bytes([0x01, 0x02, 0x03, 0x04]))
        XCTAssertEqual(try CBORDiagnostic.read(#""""#), .text(""))
        XCTAssertEqual(try CBORDiagnostic.read(#""IETF""#), .text("IETF"))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\"b""#), .text(#"a"b"#))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\\b""#), .text(#"a\b"#))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\nb""#), .text("a\nb"))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\tb""#), .text("a\tb"))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\bb""#), .text("a\u{08}b"))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\fb""#), .text("a\u{0C}b"))
        XCTAssertEqual(try CBORDiagnostic.read(#""a\u0001b""#), .text("a\u{01}b"))
        XCTAssertEqual(try CBORDiagnostic.read(#""\u00e9""#), .text("\u{e9}"))
    }

    func testReaderContainers() throws {
        XCTAssertEqual(try CBORDiagnostic.read("[]"), .array([]))
        XCTAssertEqual(try CBORDiagnostic.read("[1, 2, 3]"), .array([.uint(1), .uint(2), .uint(3)]))
        XCTAssertEqual(try CBORDiagnostic.read("{}"), .map([]))
        XCTAssertEqual(try CBORDiagnostic.read("{1: 2, 3: 4}"), .map([
            (key: .uint(1), value: .uint(2)),
            (key: .uint(3), value: .uint(4))
        ]))
        XCTAssertEqual(try CBORDiagnostic.read(#"{"a": 1, "b": [2, 3]}"#), .map([
            (key: .text("a"), value: .uint(1)),
            (key: .text("b"), value: .array([.uint(2), .uint(3)]))
        ]))
    }

    func testReaderTagsAndSimple() throws {
        XCTAssertEqual(try CBORDiagnostic.read("0(\"2013-03-21T20:04:00Z\")"),
                       .tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertEqual(try CBORDiagnostic.read("1(1363896240)"), .tag(1, .uint(1363896240)))
        XCTAssertEqual(try CBORDiagnostic.read("23(h'01020304')"), .tag(23, .bytes([0x01, 0x02, 0x03, 0x04])))
        XCTAssertEqual(try CBORDiagnostic.read("simple(16)"), .simple(16))
        XCTAssertEqual(try CBORDiagnostic.read("simple(24)"), .simple(24))
        XCTAssertEqual(try CBORDiagnostic.read("simple(255)"), .simple(255))
    }

    func testReaderKeywords() throws {
        XCTAssertEqual(try CBORDiagnostic.read("false"), .falseValue)
        XCTAssertEqual(try CBORDiagnostic.read("true"), .trueValue)
        XCTAssertEqual(try CBORDiagnostic.read("null"), .null)
        XCTAssertEqual(try CBORDiagnostic.read("undefined"), .undefined)
    }

    func testReaderFloats() throws {
        let nan = try CBORDiagnostic.read("NaN")
        XCTAssertEqual(nan, .double(.nan))
        XCTAssertEqual(try CBORDiagnostic.read("Infinity"), .double(.infinity))
        XCTAssertEqual(try CBORDiagnostic.read("-Infinity"), .double(-.infinity))
        XCTAssertEqual(try CBORDiagnostic.read("1363896240.5"), .double(1363896240.5))
        XCTAssertEqual(try CBORDiagnostic.read("1.0"), .double(1.0))
        XCTAssertEqual(try CBORDiagnostic.read("0.5"), .double(0.5))
        XCTAssertEqual(try CBORDiagnostic.read("1e3"), .double(1000.0))
        XCTAssertEqual(try CBORDiagnostic.read("-1.5e-2"), .double(-0.015))
    }

    func testReaderWhitespace() throws {
        XCTAssertEqual(try CBORDiagnostic.read("  1  "), .uint(1))
        XCTAssertEqual(try CBORDiagnostic.read("[ 1 , 2 ]"), .array([.uint(1), .uint(2)]))
        XCTAssertEqual(try CBORDiagnostic.read("{ 1 : 2 }"), .map([(key: .uint(1), value: .uint(2))]))
    }

    // MARK: - Writer/reader round-trip

    func testRoundTrip() throws {
        let values: [CBORValue] = [
            .uint(0), .uint(24), .uint(UInt64.max),
            .negint(0), .negint(UInt64.max),
            .bytes([]), .bytes([0x01, 0x02, 0x03, 0x04]),
            .text(""), .text("IETF"), .text(#"a"b\n\t"#),
            .array([]), .array([.uint(1), .array([.uint(2), .uint(3)])]),
            .map([]), .map([(key: .uint(1), value: .uint(2)), (key: .uint(3), value: .uint(4))]),
            .tag(0, .text("2013-03-21T20:04:00Z")),
            .tag(1, .uint(1363896240)),
            .simple(16), .simple(24), .simple(255),
            .falseValue, .trueValue, .null, .undefined,
            .double(.nan), .double(.infinity), .double(-.infinity),
            .double(1363896240.5), .double(0.0), .half(Float16(1.0)), .single(Float32(0.5))
        ]
        for v in values {
            let written = CBORDiagnostic.write(v)
            let read = try CBORDiagnostic.read(written)
            XCTAssertEqual(read, v, "round-trip failed for \(written)")
            XCTAssertEqual(CBORDiagnostic.write(read), written, "re-write mismatch for \(written)")
        }
    }

    // MARK: - Reader errors

    func testReaderErrors() {
        // Trailing data.
        XCTAssertThrowsError(try CBORDiagnostic.read("1 2")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .trailing(2))
        }
        // Empty input.
        XCTAssertThrowsError(try CBORDiagnostic.read("")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated array.
        XCTAssertThrowsError(try CBORDiagnostic.read("[1, 2")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated map.
        XCTAssertThrowsError(try CBORDiagnostic.read("{1: 2")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated text.
        XCTAssertThrowsError(try CBORDiagnostic.read(#""abc"#)) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated bytes.
        XCTAssertThrowsError(try CBORDiagnostic.read("h'0102")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Odd-length hex.
        XCTAssertThrowsError(try CBORDiagnostic.read("h'010'")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badHex(6))
        }
        // Unterminated bytes.
        XCTAssertThrowsError(try CBORDiagnostic.read("h'0102")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Bad hex digit.
        XCTAssertThrowsError(try CBORDiagnostic.read("h'0g02'")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badHex(3))
        }
        // Bad escape.
        XCTAssertThrowsError(try CBORDiagnostic.read(#""a\qb""#)) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badEscape(3))
        }
        // Numbers that JSON does not have, and one that no float holds.
        for text in ["1.", "01", "1e", "1.5e+", "1e999", "00.5"] {
            XCTAssertThrowsError(try CBORDiagnostic.read(text), text) {
                XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badNumber(0))
            }
        }
        // Negative zero is not a valid integer (must be >= 1).
        XCTAssertThrowsError(try CBORDiagnostic.read("-0")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badNumber(1))
        }
        // Unknown keyword.
        XCTAssertThrowsError(try CBORDiagnostic.read("foo")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badCharacter(0))
        }
        // simple() out of range.
        XCTAssertThrowsError(try CBORDiagnostic.read("simple(256)")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .badNumber(7))
        }
        // Missing colon in map.
        XCTAssertThrowsError(try CBORDiagnostic.read("{1 2}")) {
            XCTAssertEqual($0 as? CBORDiagnostic.DiagnosticError, .expected(":", 3))
        }
    }
}

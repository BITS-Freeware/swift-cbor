import Foundation
import XCTest
@testable import CBOR

/// M4 unit tests: the diagnostic notation writer and reader.
final class DiagnosticTests: XCTestCase {

    // MARK: - Writer

    func testWriterIntegers() {
        XCTAssertEqual(Diagnostic.write(.uint(0)), "0")
        XCTAssertEqual(Diagnostic.write(.uint(23)), "23")
        XCTAssertEqual(Diagnostic.write(.uint(24)), "24")
        XCTAssertEqual(Diagnostic.write(.uint(0xffff)), "65535")
        XCTAssertEqual(Diagnostic.write(.uint(0xffffffff)), "4294967295")
        XCTAssertEqual(Diagnostic.write(.uint(UInt64.max)), "18446744073709551615")
        // negint(n) is -(n + 1).
        XCTAssertEqual(Diagnostic.write(.negint(0)), "-1")
        XCTAssertEqual(Diagnostic.write(.negint(1)), "-2")
        XCTAssertEqual(Diagnostic.write(.negint(23)), "-24")
        XCTAssertEqual(Diagnostic.write(.negint(UInt64.max)), "-18446744073709551616")
    }

    func testWriterBytesAndText() {
        XCTAssertEqual(Diagnostic.write(.bytes([])), "h''")
        XCTAssertEqual(Diagnostic.write(.bytes([0x01, 0x02, 0x03, 0x04])), "h'01020304'")
        XCTAssertEqual(Diagnostic.write(.text("")), "\"\"")
        XCTAssertEqual(Diagnostic.write(.text("IETF")), "\"IETF\"")
        XCTAssertEqual(Diagnostic.write(.text("a\"b")), "\"a\\\"b\"")
        XCTAssertEqual(Diagnostic.write(.text("a\\b")), "\"a\\\\b\"")
        XCTAssertEqual(Diagnostic.write(.text("a\nb")), "\"a\\nb\"")
        XCTAssertEqual(Diagnostic.write(.text("a\tb")), "\"a\\tb\"")
        XCTAssertEqual(Diagnostic.write(.text("a\u{08}b")), "\"a\\bb\"")
        XCTAssertEqual(Diagnostic.write(.text("a\u{0C}b")), "\"a\\fb\"")
        XCTAssertEqual(Diagnostic.write(.text("a\u{01}b")), "\"a\\u0001b\"")
    }

    func testWriterContainers() {
        XCTAssertEqual(Diagnostic.write(.array([])), "[]")
        XCTAssertEqual(Diagnostic.write(.array([.uint(1), .uint(2), .uint(3)])), "[1, 2, 3]")
        XCTAssertEqual(Diagnostic.write(.map([])), "{}")
        XCTAssertEqual(Diagnostic.write(.map([
            (key: .uint(1), value: .uint(2)),
            (key: .uint(3), value: .uint(4))
        ])), "{1: 2, 3: 4}")
        XCTAssertEqual(Diagnostic.write(.map([
            (key: .text("a"), value: .uint(1)),
            (key: .text("b"), value: .array([.uint(2), .uint(3)]))
        ])), "{\"a\": 1, \"b\": [2, 3]}")
    }

    func testWriterTagsAndSimple() {
        XCTAssertEqual(Diagnostic.write(.tag(0, .text("2013-03-21T20:04:00Z"))),
                       "0(\"2013-03-21T20:04:00Z\")")
        XCTAssertEqual(Diagnostic.write(.tag(1, .uint(1363896240))), "1(1363896240)")
        XCTAssertEqual(Diagnostic.write(.tag(23, .bytes([0x01, 0x02, 0x03, 0x04]))),
                       "23(h'01020304')")
        XCTAssertEqual(Diagnostic.write(.simple(16)), "simple(16)")
        XCTAssertEqual(Diagnostic.write(.simple(24)), "simple(24)")
        XCTAssertEqual(Diagnostic.write(.simple(255)), "simple(255)")
    }

    func testWriterKeywords() {
        XCTAssertEqual(Diagnostic.write(.falseValue), "false")
        XCTAssertEqual(Diagnostic.write(.trueValue), "true")
        XCTAssertEqual(Diagnostic.write(.null), "null")
        XCTAssertEqual(Diagnostic.write(.undefined), "undefined")
    }

    func testWriterFloats() {
        XCTAssertEqual(Diagnostic.write(.double(.nan)), "NaN")
        XCTAssertEqual(Diagnostic.write(.double(.infinity)), "Infinity")
        XCTAssertEqual(Diagnostic.write(.double(-.infinity)), "-Infinity")
        XCTAssertEqual(Diagnostic.write(.double(1363896240.5)), "1363896240.5")
        XCTAssertEqual(Diagnostic.write(.half(Float16(1.0))), "1.0")
        XCTAssertEqual(Diagnostic.write(.single(Float32(0.5))), "0.5")
        XCTAssertEqual(Diagnostic.write(.double(0.0)), "0.0")
        XCTAssertEqual(Diagnostic.write(.double(-0.0)), "-0.0")
    }

    // MARK: - Reader

    func testReaderIntegers() throws {
        XCTAssertEqual(try Diagnostic.read("0"), .uint(0))
        XCTAssertEqual(try Diagnostic.read("23"), .uint(23))
        XCTAssertEqual(try Diagnostic.read("24"), .uint(24))
        XCTAssertEqual(try Diagnostic.read("65535"), .uint(0xffff))
        XCTAssertEqual(try Diagnostic.read("4294967295"), .uint(0xffffffff))
        XCTAssertEqual(try Diagnostic.read("18446744073709551615"), .uint(UInt64.max))
        XCTAssertEqual(try Diagnostic.read("-1"), .negint(0))
        XCTAssertEqual(try Diagnostic.read("-2"), .negint(1))
        XCTAssertEqual(try Diagnostic.read("-24"), .negint(23))
        XCTAssertEqual(try Diagnostic.read("-18446744073709551616"), .negint(UInt64.max))
    }

    func testReaderBytesAndText() throws {
        XCTAssertEqual(try Diagnostic.read("h''"), .bytes([]))
        XCTAssertEqual(try Diagnostic.read("h'01020304'"), .bytes([0x01, 0x02, 0x03, 0x04]))
        XCTAssertEqual(try Diagnostic.read(#""""#), .text(""))
        XCTAssertEqual(try Diagnostic.read(#""IETF""#), .text("IETF"))
        XCTAssertEqual(try Diagnostic.read(#""a\"b""#), .text(#"a"b"#))
        XCTAssertEqual(try Diagnostic.read(#""a\\b""#), .text(#"a\b"#))
        XCTAssertEqual(try Diagnostic.read(#""a\nb""#), .text("a\nb"))
        XCTAssertEqual(try Diagnostic.read(#""a\tb""#), .text("a\tb"))
        XCTAssertEqual(try Diagnostic.read(#""a\bb""#), .text("a\u{08}b"))
        XCTAssertEqual(try Diagnostic.read(#""a\fb""#), .text("a\u{0C}b"))
        XCTAssertEqual(try Diagnostic.read(#""a\u0001b""#), .text("a\u{01}b"))
        XCTAssertEqual(try Diagnostic.read(#""\u00e9""#), .text("\u{e9}"))
    }

    func testReaderContainers() throws {
        XCTAssertEqual(try Diagnostic.read("[]"), .array([]))
        XCTAssertEqual(try Diagnostic.read("[1, 2, 3]"), .array([.uint(1), .uint(2), .uint(3)]))
        XCTAssertEqual(try Diagnostic.read("{}"), .map([]))
        XCTAssertEqual(try Diagnostic.read("{1: 2, 3: 4}"), .map([
            (key: .uint(1), value: .uint(2)),
            (key: .uint(3), value: .uint(4))
        ]))
        XCTAssertEqual(try Diagnostic.read(#"{"a": 1, "b": [2, 3]}"#), .map([
            (key: .text("a"), value: .uint(1)),
            (key: .text("b"), value: .array([.uint(2), .uint(3)]))
        ]))
    }

    func testReaderTagsAndSimple() throws {
        XCTAssertEqual(try Diagnostic.read("0(\"2013-03-21T20:04:00Z\")"),
                       .tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertEqual(try Diagnostic.read("1(1363896240)"), .tag(1, .uint(1363896240)))
        XCTAssertEqual(try Diagnostic.read("23(h'01020304')"), .tag(23, .bytes([0x01, 0x02, 0x03, 0x04])))
        XCTAssertEqual(try Diagnostic.read("simple(16)"), .simple(16))
        XCTAssertEqual(try Diagnostic.read("simple(24)"), .simple(24))
        XCTAssertEqual(try Diagnostic.read("simple(255)"), .simple(255))
    }

    func testReaderKeywords() throws {
        XCTAssertEqual(try Diagnostic.read("false"), .falseValue)
        XCTAssertEqual(try Diagnostic.read("true"), .trueValue)
        XCTAssertEqual(try Diagnostic.read("null"), .null)
        XCTAssertEqual(try Diagnostic.read("undefined"), .undefined)
    }

    func testReaderFloats() throws {
        let nan = try Diagnostic.read("NaN")
        XCTAssertEqual(nan, .double(.nan))
        XCTAssertEqual(try Diagnostic.read("Infinity"), .double(.infinity))
        XCTAssertEqual(try Diagnostic.read("-Infinity"), .double(-.infinity))
        XCTAssertEqual(try Diagnostic.read("1363896240.5"), .double(1363896240.5))
        XCTAssertEqual(try Diagnostic.read("1.0"), .double(1.0))
        XCTAssertEqual(try Diagnostic.read("0.5"), .double(0.5))
        XCTAssertEqual(try Diagnostic.read("1e3"), .double(1000.0))
        XCTAssertEqual(try Diagnostic.read("-1.5e-2"), .double(-0.015))
    }

    func testReaderWhitespace() throws {
        XCTAssertEqual(try Diagnostic.read("  1  "), .uint(1))
        XCTAssertEqual(try Diagnostic.read("[ 1 , 2 ]"), .array([.uint(1), .uint(2)]))
        XCTAssertEqual(try Diagnostic.read("{ 1 : 2 }"), .map([(key: .uint(1), value: .uint(2))]))
    }

    // MARK: - Writer/reader round-trip

    func testRoundTrip() throws {
        let values: [Value] = [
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
            let written = Diagnostic.write(v)
            let read = try Diagnostic.read(written)
            XCTAssertEqual(read, v, "round-trip failed for \(written)")
            XCTAssertEqual(Diagnostic.write(read), written, "re-write mismatch for \(written)")
        }
    }

    // MARK: - Reader errors

    func testReaderErrors() {
        // Trailing data.
        XCTAssertThrowsError(try Diagnostic.read("1 2")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .trailing(2))
        }
        // Empty input.
        XCTAssertThrowsError(try Diagnostic.read("")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated array.
        XCTAssertThrowsError(try Diagnostic.read("[1, 2")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated map.
        XCTAssertThrowsError(try Diagnostic.read("{1: 2")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated text.
        XCTAssertThrowsError(try Diagnostic.read(#""abc"#)) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Unterminated bytes.
        XCTAssertThrowsError(try Diagnostic.read("h'0102")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Odd-length hex.
        XCTAssertThrowsError(try Diagnostic.read("h'010'")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badHex(6))
        }
        // Unterminated bytes.
        XCTAssertThrowsError(try Diagnostic.read("h'0102")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .unexpectedEnd)
        }
        // Bad hex digit.
        XCTAssertThrowsError(try Diagnostic.read("h'0g02'")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badHex(3))
        }
        // Bad escape.
        XCTAssertThrowsError(try Diagnostic.read(#""a\qb""#)) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badEscape(3))
        }
        // Numbers that JSON does not have, and one that no float holds.
        for text in ["1.", "01", "1e", "1.5e+", "1e999", "00.5"] {
            XCTAssertThrowsError(try Diagnostic.read(text), text) {
                XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badNumber(0))
            }
        }
        // Negative zero is not a valid integer (must be >= 1).
        XCTAssertThrowsError(try Diagnostic.read("-0")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badNumber(1))
        }
        // Unknown keyword.
        XCTAssertThrowsError(try Diagnostic.read("foo")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badCharacter(0))
        }
        // simple() out of range.
        XCTAssertThrowsError(try Diagnostic.read("simple(256)")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .badNumber(7))
        }
        // Missing colon in map.
        XCTAssertThrowsError(try Diagnostic.read("{1 2}")) {
            XCTAssertEqual($0 as? Diagnostic.DiagnosticError, .expected(":", 3))
        }
    }
}

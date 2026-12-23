import XCTest
@testable import CBOR

/// Diagnostic notation must read text by Unicode scalar: a combining mark
/// next to a quote, escape or digit must not change how the text parses.
final class DiagnosticUnicodeTests: XCTestCase {

    func testTextWithCombiningMarksRoundTrips() throws {
        for s in ["\u{301}", "\u{301}a", "a\u{301}", "\u{1F}\u{301}", "\"\u{301}", "\\\u{301}",
                  "\u{FEFF}", "\u{663}\u{FF19}", "\u{10FFFF}"] {
            let text = CBORDiagnostic.write(.text(s))
            let back = try CBORDiagnostic.read(text)
            guard case .text(let t) = back else { return XCTFail("not text: \(text)") }
            XCTAssertEqual(Array(t.unicodeScalars), Array(s.unicodeScalars), text)
        }
        // A combining mark straight after the closing quote is not part of the string.
        XCTAssertThrowsError(try CBORDiagnostic.read("\"a\"\u{301}"))
        XCTAssertEqual(try CBORDiagnostic.read("[\"a\", h'01']"), .array([.text("a"), .bytes([1])]))
    }

    func testSurrogatePairEscapes() throws {
        XCTAssertEqual(try CBORDiagnostic.read(#""\uD83D\uDE00""#), .text("\u{1F600}"))
        XCTAssertEqual(try CBORDiagnostic.read(#""\ud83d\ude00x""#), .text("\u{1F600}x"))
        for lone in [#""\uD800""#, #""\uDC00""#, #""\uD800\u0041""#, #""\uD800x""#] {
            XCTAssertThrowsError(try CBORDiagnostic.read(lone), lone)
        }
    }

    func testOnlyASCIIDigitsAreNumbers() {
        // U+0663 ARABIC-INDIC DIGIT THREE and U+FF19 FULLWIDTH DIGIT NINE.
        for text in ["\u{663}", "-\u{663}", "1\u{663}", "1.\u{663}", "simple(\u{663})", "h'\u{663}3'",
                     "1\u{301}", "\u{301}"] {
            XCTAssertThrowsError(try CBORDiagnostic.read(text), text)
        }
        XCTAssertEqual(try CBORDiagnostic.read("-12"), .negint(11))
    }
}

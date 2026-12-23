import Foundation
import XCTest
@testable import CBOR

/// Equality of values (RFC 8949 section 5.6.1), maps with equal keys, and
/// the parts of the diagnostic notation that only the reader knows.
final class EquivalenceTests: XCTestCase {
    private func assertEqual(_ a: CBORValue, _ b: CBORValue, _ expected: Bool, line: UInt = #line) {
        XCTAssertEqual(a == b, expected, "\(a) and \(b)", line: line)
        XCTAssertEqual(b == a, expected, line: line)
        if expected { XCTAssertEqual(a.hashValue, b.hashValue, line: line) }
    }

    func testTextIsComparedByBytes() {
        assertEqual(.text("\u{E9}"), .text("e\u{301}"), false)
        assertEqual(.text("\u{E9}"), .text("\u{E9}"), true)
        XCTAssertEqual(Set<CBORValue>([.text("\u{E9}"), .text("e\u{301}")]).count, 2)
    }

    func testMapsAreEqualInAnyOrder() {
        let (one, two): (CBORValue, CBORValue) = (.uint(1), .uint(2))
        assertEqual(.map([(one, two), (two, one)]), .map([(two, one), (one, two)]), true)
        assertEqual(.map([(one, two), (two, one)]), .map([(one, one), (two, two)]), false)
        assertEqual(.map([(one, one), (one, one), (two, two)]), .map([(one, one), (two, two), (two, two)]), false)
        assertEqual(.map([(one, .half(-0.0)), (two, .falseValue)]), .map([(two, .simple(20)), (one, .double(0))]), true)
        assertEqual(.array([.map([(one, two), (two, one)]), one]), .array([.map([(two, one), (one, two)]), two]), false)
        assertEqual(.tag(1, .map([(one, two), (two, one)])), .tag(1, .map([(two, one), (one, two)])), true)
    }

    func testSimpleValuesWithNames() {
        assertEqual(.simple(20), .falseValue, true)
        assertEqual(.simple(21), .trueValue, true)
        assertEqual(.simple(22), .null, true)
        assertEqual(.simple(23), .undefined, true)
        assertEqual(.simple(21), .falseValue, false)
        assertEqual(.simple(1), .uint(1), false)
    }

    /// The work may not double with each level.
    func testMapsInsideKeysOfMaps() throws {
        func nested(_ last: UInt64, reversed: Bool) -> CBORValue {
            var value = CBORValue.uint(last)
            for _ in 0..<80 {
                let entries: [(key: CBORValue, value: CBORValue)] = [(value, .uint(1)), (.uint(2), .uint(3))]
                value = .map(reversed ? entries.reversed() : entries)
            }
            return value
        }
        let start = Date()
        assertEqual(nested(1, reversed: false), nested(1, reversed: true), true)
        assertEqual(nested(1, reversed: false), nested(2, reversed: true), false)
        let encoder = CBORValueEncoder(mode: .deterministic)
        XCTAssertEqual(try encoder.encode(nested(1, reversed: false)), try encoder.encode(nested(1, reversed: true)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }

    func testEqualKeysCanBeRefused() throws {
        let strict = CBORValueDecoder(limits: .init(rejectsDuplicateKeys: true))
        for (hex, offset) in [("a201020103", 3), ("bf01020103ff", 3), ("a2f9000001f9800002", 5), ("81a2a10102f6a10102f6", 6)] {
            let bytes = VectorHarness.hexToBytes(hex)
            XCTAssertNoThrow(try CBORValueDecoder().decode(bytes), hex)
            XCTAssertThrowsError(try strict.decode(bytes), hex) {
                XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .duplicateKey, hex)
                XCTAssertEqual(($0 as? CBORDecodingError)?.offset, offset, hex)
            }
        }
        // An integer, the same number as a float, and their text differ.
        XCTAssertNoThrow(try strict.decode(VectorHarness.hexToBytes("a30102f93c0002613102")))
        XCTAssertThrowsError(try CBORDecoder(limits: strict.limits).decode([String: Int].self, from: VectorHarness.hexToBytes("a2616101616102")))
    }

    // MARK: - Diagnostic notation

    func testReaderKnowsEveryBaseEncoding() throws {
        let bytes = CBORValue.bytes([0x12, 0x34, 0x56, 0x78])
        for text in ["h'12345678'", "b32'CI2FM6A'", "h32'28Q5CU0'", "b64'EjRWeA'"] { XCTAssertEqual(try CBORDiagnostic.read(text), bytes, text) }
        XCTAssertEqual(try CBORDiagnostic.read("b64'-_-_'"), try CBORDiagnostic.read("b64'+/+/'"))
        XCTAssertEqual(try CBORDiagnostic.read("h'aBCd'"), .bytes([0xAB, 0xCD]))
        for bad in ["h'1'", "b64'E'", "b64'Ej'", "b32'CI2FM6B'", "b32'C'", "b16'12'", "'a'", "b64'EjRWeA=='", "h", "b64'Ej"] {
            XCTAssertThrowsError(try CBORDiagnostic.read(bad), bad)
        }
    }

    func testReaderSkipsEncodingIndicators() throws {
        XCTAssertEqual(try CBORDiagnostic.read(#"[_1 1_0, 1.5_1, "a"_2, h'01'_3, {_0 "a": 1}, 1_1(2), [_ true]]"#),
                       try CBORDiagnostic.read(#"[1, 1.5, "a", h'01', {"a": 1}, 1(2), [true]]"#))
        XCTAssertEqual(try CBORDiagnostic.read("''_"), .bytes([]))
        XCTAssertEqual(try CBORDiagnostic.read(#"""_"#), .text(""))
        XCTAssertThrowsError(try CBORDiagnostic.read("_1"))
    }

    func testReaderTakesBignums() throws {
        let vectors = [("18446744073709551616", "c249010000000000000000"), ("-18446744073709551617", "c349010000000000000000"),
                       ("-18446744073709551616", "3bffffffffffffffff"), ("4722366482869645213696", "c24a01000000000000000000")]
        for (text, hex) in vectors { XCTAssertEqual(try VectorHarness.bytesToHex(CBORValueEncoder().encode(CBORDiagnostic.read(text))), hex, text) }
    }
}

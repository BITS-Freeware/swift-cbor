import XCTest
import CBOR

/// RFC 8949 Appendix F.1: "Examples of CBOR Data Items That Are Not
/// Well-Formed".
///
/// Every example in Appendix F.1 is a syntax error (well-formedness error
/// kind 3) or a "too little data" error (kind 2). This suite asserts that the
/// decoder rejects each one.
///
/// The five subkinds of error kind 3 (syntax error) map to error kinds as
/// follows:
///
///   Subkind 1 — reserved additional information values (major type 7, ai
///               24 to 30, and the reserved ai values of other major types)
///               -> `reservedAdditionalInfo`
///   Subkind 2 — reserved two-byte encodings of simple values (f8 00, f8 01,
///               f8 18, f8 1f) -> `reservedAdditionalInfo`
///   Subkind 3 — indefinite-length string chunks that are not definite-length
///               items of the same major type -> `reservedAdditionalInfo`
///   Subkind 4 — a break code in a value position (outside an indefinite
///               item, or in a definite-length container) ->
///               `breakOutsideIndefinite`
///   Subkind 5 — major type 0, 1, 6 with additional information 31 ->
///               `reservedAdditionalInfo`
///
/// The "too little data" (kind 2) examples are split by where the input ends:
///   - ending inside a head (a length or payload that is not fully present)
///     -> `truncated`
///   - a complete head whose declared length or count extends past the end of
///     the input -> `lengthPastEnd`
final class WellFormednessTests: XCTestCase {
    private let decoder = CBORValueDecoder()

    private func hex(_ s: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = s.startIndex
        while i < s.endIndex {
            let j = s.index(i, offsetBy: 2)
            out.append(UInt8(s[i..<j], radix: 16)!)
            i = j
        }
        return out
    }

    /// Assert that decoding `hex` throws a `CBORDecodingError` of `kind`.
    private func assertRejects(_ hex: String, _ kind: CBORDecodingError.Kind,
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        do {
            _ = try decoder.decode(self.hex(hex))
            XCTFail("\(hex): expected \(kind), but decoded successfully",
                    file: file, line: line)
        } catch let e as CBORDecodingError {
            XCTAssertEqual(e.kind, kind, "\(hex): expected \(kind), got \(e.kind)",
                           file: file, line: line)
        } catch {
            XCTFail("\(hex): expected \(kind), got \(error)", file: file, line: line)
        }
    }

    // MARK: - Subkind 1: reserved additional information values.

    func testSubkind1ReservedAdditionalInfo() {
        for h in ["1c", "1d", "1e", "3c", "3d", "3e", "5c", "5d", "5e",
                  "7c", "7d", "7e", "9c", "9d", "9e", "bc", "bd", "be",
                  "dc", "dd", "de", "fc", "fd", "fe"] {
            assertRejects(h, .reservedAdditionalInfo)
        }
    }

    // MARK: - Subkind 2: reserved two-byte encodings of simple values.

    func testSubkind2ReservedTwoByteSimple() {
        // RFC 8949 section 3.3: a two-byte simple value below 32 is not
        // well-formed. Appendix F.1 lists f8 00, f8 01, f8 18 and f8 1f.
        for b in 0x00...0x1f {
            assertRejects("f8" + String(format: "%02x", b), .reservedAdditionalInfo)
        }
    }

    // MARK: - Subkind 3: indefinite-length string chunks of the wrong type.

    func testSubkind3WrongTypeChunks() {
        for h in ["5f00ff", "5f21ff", "5f6100ff", "5f80ff", "5fa0ff",
                  "5fc000ff", "5fe0ff", "7f4100ff"] {
            assertRejects(h, .reservedAdditionalInfo)
        }
    }

    func testSubkind3IndefiniteChunks() {
        for h in ["5f5f4100ffff", "7f7f6100ffff"] {
            assertRejects(h, .reservedAdditionalInfo)
        }
    }

    // MARK: - Subkind 4: break code in a value position.

    func testSubkind4BreakOutsideIndefinite() {
        for h in ["ff", "81ff", "8200ff", "a1ff", "a1ff00", "a100ff",
                  "a20000ff", "9f81ff", "9f829f819f9fffffffff",
                  "bf00ff", "bf000000ff"] {
            assertRejects(h, .breakOutsideIndefinite)
        }
    }

    // MARK: - Subkind 5: major type 0, 1, 6 with additional information 31.

    func testSubkind5ReservedLengths() {
        for h in ["1f", "3f", "df"] {
            assertRejects(h, .reservedAdditionalInfo)
        }
    }

    // MARK: - Too little data: input ends inside a head.

    func testTruncatedInHead() {
        for h in ["18", "19", "1a", "1b", "1901", "1a0102",
                  "1b01020304050607", "38", "58", "78", "98", "9a01ff00",
                  "b8", "d8", "f8", "f900", "fa0000", "fb000000"] {
            assertRejects(h, .truncated)
        }
    }

    // MARK: - Too little data: a declared length or count extends past the
    // end of the input.

    func testLengthPastEnd() {
        for h in ["41", "61", "5affffffff00", "5bffffffffffffffff010203",
                  "7affffffff00", "7b7fffffffffffffff010203"] {
            assertRejects(h, .lengthPastEnd)
        }
    }

    // MARK: - Too little data: definite-length maps and arrays not closed
    // with enough items.

    func testTruncatedContainers() {
        for h in ["81", "8181818181818181", "8200", "a1", "a20102",
                  "a100", "a2000000"] {
            assertRejects(h, .truncated)
        }
    }

    // MARK: - Too little data: tag number not followed by tag content.

    func testTruncatedTag() {
        assertRejects("c0", .truncated)
    }

    // MARK: - Too little data: indefinite-length strings not closed by a
    // break stop code.

    func testTruncatedIndefiniteStrings() {
        for h in ["5f4100", "7f6100"] {
            assertRejects(h, .truncated)
        }
    }

    // MARK: - Too little data: indefinite-length maps and arrays not closed
    // by a break stop code.

    func testTruncatedIndefiniteContainers() {
        for h in ["9f", "9f0102", "bf", "bf01020102", "819f", "9f8000",
                  "9f9f9f9f9fffffffff", "9f819f819f9fffffff"] {
            assertRejects(h, .truncated)
        }
    }
}

import Foundation
import XCTest
@testable import CBOR

/// M4 conformance: the diagnostic notation (RFC 8949 section 8).
///
/// Two directions are checked against the vendored vectors' `diagnostic`
/// field:
///
/// - **Writer**: for every vector whose `diagnostic` field is a
///   definite-length form, decode the hex to a `CBORValue` and assert that
///   `CBORDiagnostic.write` reproduces the exact `diagnostic` string. This
///   proves the writer emits the canonical RFC form.
/// - **Reader**: for every vector with a `diagnostic` field, parse it with
///   `CBORDiagnostic.read` and assert that writing the result back yields the
///   same string (a round-trip). This proves the reader parses every form,
///   including the indefinite-length `_` marker, back to a value the writer
///   can re-emit.
///
/// The one indefinite-length vector (`5f42010243030405ff`, diagnostic
/// `(_ h'0102', h'030405')`) is excluded from the writer test: the `CBORValue`
/// data model does not keep chunk boundaries, so the writer emits the
/// single byte string `h'0102030405'`. It is still covered by the reader
/// test, which proves the reader accepts the `_` form.
final class DiagnosticConformanceTests: XCTestCase {

    /// The single vector whose diagnostic uses the indefinite-length `_`
    /// form. The writer cannot reproduce it (see the class doc), so it is
    /// excluded from the writer test but included in the reader test.
    static let indefiniteHex = "5f42010243030405ff"

    /// Vectors the vendored file (taken from RFC 7049's appendix) marks as
    /// valid but RFC 8949 does not: `f818` (simple(24)) is a two-byte
    /// simple value below 32, which RFC 8949 section 3.3 makes not
    /// well-formed (Appendix F.1 lists it). The decoder must refuse them.
    static let notWellFormedUnderRFC8949: Set<String> = ["f818"]

    func testVectorsOutdatedByRFC8949AreRefused() throws {
        let vectors = try VectorHarness.loadVectors()
        let present = Set(vectors.map(\.hex)).intersection(Self.notWellFormedUnderRFC8949)
        XCTAssertEqual(present, Self.notWellFormedUnderRFC8949)
        for hex in present {
            XCTAssertThrowsError(try CBORValueDecoder().decode(VectorHarness.hexToBytes(hex)), hex) {
                XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .reservedAdditionalInfo)
            }
        }
    }

    func testWriterMatchesDiagnosticField() throws {
        let vectors = try VectorHarness.loadVectors()
        let decoder = CBORValueDecoder()
        var failures: [String] = []
        var checked = 0
        for v in vectors where v.diagnostic != nil {
            if v.hex == Self.indefiniteHex { continue }
            if Self.notWellFormedUnderRFC8949.contains(v.hex) { continue }
            checked += 1
            let bytes = VectorHarness.hexToBytes(v.hex)
            do {
                let (value, _) = try decoder.decode(bytes)
                let written = CBORDiagnostic.write(value)
                if written != v.diagnostic {
                    failures.append("\(v.hex): wrote \(written), expected \(v.diagnostic!)")
                }
            } catch {
                failures.append("\(v.hex): decode threw \(error)")
            }
        }
        XCTAssertEqual(failures, [], "writer mismatches: \(failures)")
        XCTAssertGreaterThan(checked, 0, "no definite-length diagnostic vectors were checked")
    }

    func testReaderRoundTripsDiagnosticField() throws {
        let vectors = try VectorHarness.loadVectors()
        var failures: [String] = []
        var checked = 0
        for v in vectors where v.diagnostic != nil {
            checked += 1
            do {
                let value = try CBORDiagnostic.read(v.diagnostic!)
                let written = CBORDiagnostic.write(value)
                // The data model does not keep chunk boundaries, so the one
                // indefinite-length byte string re-emits as one byte string.
                let expected = (v.hex == Self.indefiniteHex)
                    ? "h'0102030405'"
                    : v.diagnostic!
                if written != expected {
                    failures.append("\(v.hex): read+write \(written), expected \(expected)")
                }
            } catch {
                failures.append("\(v.hex): read threw \(error)")
            }
        }
        XCTAssertEqual(failures, [], "reader round-trip mismatches: \(failures)")
        // Every one of the 23 diagnostic vectors, including the indefinite
        // one, must be parseable by the reader.
        XCTAssertEqual(checked, 23, "expected 23 diagnostic vectors, got \(checked)")
    }

    /// The reader must accept the indefinite-length `_` forms and produce the
    /// same value as the bytes they stand for. RFC 8949 section 8.1:
    /// `(_ h'0123', h'4567')` is an indefinite-length byte string (its value
    /// is the concatenation of the chunks), and `[_ ...]` / `{_ ...}` are
    /// indefinite-length arrays and maps.
    func testReaderAcceptsIndefiniteMarker() throws {
        let indefinite = try CBORDiagnostic.read("(_ h'0102', h'030405')")
        XCTAssertEqual(indefinite, .bytes([0x01, 0x02, 0x03, 0x04, 0x05]))
        XCTAssertEqual(indefinite, try CBORValueDecoder().decode(VectorHarness.hexToBytes(Self.indefiniteHex)).value)
        XCTAssertEqual(try CBORDiagnostic.read(#"(_ "strea", "ming")"#), .text("streaming"))
        XCTAssertEqual(try CBORDiagnostic.read("[_ ]"), .array([]))
        XCTAssertEqual(try CBORDiagnostic.read("{_ }"), .map([]))
        XCTAssertEqual(try CBORDiagnostic.read("[_ 1, [2, 3], [_ 4, 5]]"),
                       try CBORValueDecoder().decode(VectorHarness.hexToBytes("9f018202039f0405ffff")).value)
        XCTAssertEqual(try CBORDiagnostic.read(#"{_ "a": 1, "b": [_ ]}"#),
                       try CBORValueDecoder().decode(VectorHarness.hexToBytes("bf61610161629fffff")).value)
        XCTAssertEqual(try CBORDiagnostic.read("[1, [_ 2]]"), .array([.uint(1), .array([.uint(2)])]))
    }

    func testReaderRefusesMisplacedIndefiniteMarker() {
        for text in ["(_ h'01', \"a\")", "(_ 1)", "(_ [])", "_ 1", "[1, _ 2]", "{1: _ 2}", "(h'01')", "(_ (_ h'01'))"] {
            XCTAssertThrowsError(try CBORDiagnostic.read(text), text)
        }
    }
}

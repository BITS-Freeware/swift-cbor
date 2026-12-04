import Foundation
import XCTest
@testable import CBOR

/// M4 conformance: the diagnostic notation (RFC 8949 section 8).
///
/// Two directions are checked against the vendored vectors' `diagnostic`
/// field:
///
/// - **Writer**: for every vector whose `diagnostic` field is a
///   definite-length form, decode the hex to a `Value` and assert that
///   `Diagnostic.write` reproduces the exact `diagnostic` string. This
///   proves the writer emits the canonical RFC form.
/// - **Reader**: for every vector with a `diagnostic` field, parse it with
///   `Diagnostic.read` and assert that writing the result back yields the
///   same string (a round-trip). This proves the reader parses every form,
///   including the indefinite-length `_` marker, back to a value the writer
///   can re-emit.
///
/// The one indefinite-length vector (`5f42010243030405ff`, diagnostic
/// `(_ h'0102', h'030405')`) is excluded from the writer test: the `Value`
/// data model normalizes indefinite-length items to definite length, so the
/// writer emits `[h'0102', h'030405']`. It is still covered by the reader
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
                let written = Diagnostic.write(value)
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
                let value = try Diagnostic.read(v.diagnostic!)
                let written = Diagnostic.write(value)
                // The writer normalizes indefinite-length containers to
                // definite length (the data model does not distinguish them),
                // so the one indefinite vector re-emits in definite form.
                let expected = (v.hex == Self.indefiniteHex)
                    ? "[h'0102', h'030405']"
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

    /// The reader must accept the indefinite-length `_` form and produce the
    /// same value as the definite-length form (the data model normalizes
    /// indefinite to definite length).
    func testReaderAcceptsIndefiniteMarker() throws {
        let indefinite = try Diagnostic.read("(_ h'0102', h'030405')")
        let definite = try Diagnostic.read("[h'0102', h'030405']")
        XCTAssertEqual(indefinite, definite,
                       "indefinite and definite forms must parse to the same value")
        XCTAssertEqual(indefinite, .array([.bytes([0x01, 0x02]), .bytes([0x03, 0x04, 0x05])]))
    }
}

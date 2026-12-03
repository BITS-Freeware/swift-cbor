import Foundation
import XCTest
@testable import CBOR

/// Runs every vendored CBOR test vector through the decoder and encoder.
///
/// The vectors are the RFC 8949 Appendix A examples (hex, decoded value and
/// diagnostic form), vendored under `Tests/Conformance/test-vectors/`.
///
/// As the library is built out, more vectors pass. Vectors that are expected
/// to fail at the current milestone are listed explicitly below and asserted
/// against, so nothing is skipped silently. In M0 the decoder and encoder are
/// stubs, so every vector the test can process is expected to fail; the sets
/// shrink as M2 (decode) and M3 (encode) land.
final class ConformanceTests: XCTestCase {

    /// Every vector with a `decoded` value the decoder must produce.
    /// With the M2 decoder implemented, all 57 constructable vectors decode
    /// correctly. The two bignum vectors `c249010000000000000000` (2^64) and
    /// `c349010000000000000000` (-(2^64 + 1)) are excluded: their decoded
    /// values overflow the CBOR data model's integer range and are not
    /// constructable from the JSON oracle.
    static let expectedDecodeFailures: Set<String> = []

    /// Every `roundtrip: true` vector with a constructable `decoded` value
    /// that the encoder must reproduce byte-for-byte.
    /// Generated from `appendix_a.json` (47 vectors). The two bignum vectors
    /// `c249010000000000000000` (2^64) and `c349010000000000000000`
    /// (-(2^64 + 1)) are excluded: their decoded values overflow the CBOR
    /// data model's integer range and are not constructable from the JSON
    /// oracle.
    static let expectedEncodeFailures: Set<String> = [
        "00", "01", "0a", "17", "1818",
        "1819", "1864", "1903e8", "1a000f4240", "1b000000e8d4a51000",
        "1bffffffffffffffff", "3bffffffffffffffff", "20",
        "29", "3863", "3903e7", "f90000", "f98000",
        "f93c00", "fb3ff199999999999a", "f93e00", "f97bff", "fa47c35000",
        "fa7f7fffff", "fb7e37e43c8800759c", "f90001", "f90400", "f9c400",
        "fbc010666666666666", "f4", "f5", "f6", "60",
        "6161", "6449455446", "62225c", "62c3bc", "63e6b0b4",
        "64f0908591", "80", "83010203", "8301820203820405", "98190102030405060708090a0b0c0d0e0f101112131415161718181819",
        "a0", "a26161016162820203", "826161a161626163", "a56161614161626142616361436164614461656145"
    ]

    func testLoadsAllVectors() throws {
        let vectors = try VectorHarness.loadVectors()
        XCTAssertEqual(vectors.count, 82, "expected 82 vectors, got \(vectors.count)")
        for v in vectors {
            XCTAssertFalse(v.hex.isEmpty, "a vector has no hex field")
        }
    }

    func testHexRoundTrip() {
        let samples = ["00", "1818", "1bffffffffffffffff", "64f0908591"]
        for s in samples {
            let bytes = VectorHarness.hexToBytes(s)
            XCTAssertEqual(VectorHarness.bytesToHex(bytes), s, "hex round trip failed for \(s)")
        }
    }

    func testJsonOracleMapsObjectsToMaps() throws {
        // A JSON object must map to a CBOR map (keys in order), not an array.
        let v = try ExactJSONParser.parse(#"{"a": 1, "b": [2, 3], "c": null}"#)
        let expected = CBOR.Value.map([
            (key: .text("a"), value: .uint(1)),
            (key: .text("b"), value: .array([.uint(2), .uint(3)])),
            (key: .text("c"), value: .null)
        ])
        XCTAssertEqual(v.cborValue, expected)
        XCTAssertEqual(try ExactJSONParser.parse("{}").cborValue, .map([]))
    }

    func testDecodeVectors() throws {
        let vectors = try VectorHarness.loadVectors()
        let decoder = Decoder()
        var failures: Set<String> = []
        for v in vectors where v.decoded != nil {
            guard let expected = v.decoded?.cborValue else {
                // Decoded values that overflow the CBOR data model's integer
                // range (the two bignum vectors) are not constructable from
                // the JSON oracle; they are covered by the diagnostic field
                // in M4.
                continue
            }
            let bytes = VectorHarness.hexToBytes(v.hex)
            do {
                let (value, end) = try decoder.decode(bytes)
                if value != expected || end != bytes.count {
                    failures.insert(v.hex)
                }
            } catch {
                failures.insert(v.hex)
            }
        }
        XCTAssertEqual(failures, Self.expectedDecodeFailures,
                       "decode failures \(failures.sorted()) != expected \(Self.expectedDecodeFailures.sorted())")
    }

    func testEncodeVectors() throws {
        let vectors = try VectorHarness.loadVectors()
        let encoder = Encoder(mode: .preferred)
        var failures: Set<String> = []
        var unexpectedPasses: [String] = []
        for v in vectors where v.roundtrip {
            guard let value = v.decoded?.cborValue else {
                // Roundtrip vectors without a decoded value (floats, simple
                // values, tags) are not constructable from the JSON oracle
                // yet; they are covered by the diagnostic field in M4.
                continue
            }
            do {
                let out = try encoder.encode(value)
                if VectorHarness.bytesToHex(out) == v.hex {
                    unexpectedPasses.append(v.hex)
                } else {
                    failures.insert(v.hex)
                }
            } catch {
                failures.insert(v.hex)
            }
        }
        XCTAssertEqual(failures, Self.expectedEncodeFailures,
                       "encode failures \(failures.sorted()) != expected \(Self.expectedEncodeFailures.sorted())")
        XCTAssertTrue(unexpectedPasses.isEmpty, "unexpected passes: \(unexpectedPasses)")
    }
}

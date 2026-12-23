import XCTest
@testable import CBOR

/// Every RFC 8949 Appendix A vector in both directions: the hex decodes to
/// the value its `decoded` or `diagnostic` field gives, and that value
/// encodes back to the hex when the vector is marked `roundtrip` (preferred
/// serialization), or to a shorter canonical form when it is not.
final class AppendixABothWaysTests: XCTestCase {

    private func hasNaN(_ v: CBORValue) -> Bool {
        switch v {
        case .half(let h): return h.isNaN
        case .single(let f): return f.isNaN
        case .double(let d): return d.isNaN
        case .tag(_, let c): return hasNaN(c)
        case .array(let a): return a.contains(where: hasNaN)
        case .map(let m): return m.contains { hasNaN($0.key) || hasNaN($0.value) }
        default: return false
        }
    }

    func testEveryVectorDecodesToItsDecodedAndDiagnosticForms() throws {
        let refused = DiagnosticConformanceTests.notWellFormedUnderRFC8949
        var withJSON = 0, withDiagnostic = 0
        for v in try VectorHarness.loadVectors() where !refused.contains(v.hex) {
            let bytes = VectorHarness.hexToBytes(v.hex)
            let (value, end) = try CBORValueDecoder().decode(bytes)
            XCTAssertEqual(end, bytes.count, v.hex)
            if let expected = v.decoded?.cborValue {
                withJSON += 1
                XCTAssertEqual(value, expected, v.hex)
            }
            if let diagnostic = v.diagnostic {
                withDiagnostic += 1
                XCTAssertEqual(value, try CBORDiagnostic.read(diagnostic), v.hex)
            }
        }
        // 57 vectors carry a JSON value the oracle can build, 22 a diagnostic
        // form (23 minus f818); the two bignum vectors carry neither.
        XCTAssertEqual(withJSON, 57)
        XCTAssertEqual(withDiagnostic, 22)
    }

    func testRoundtripVectorsEncodeToTheirExactHex() throws {
        let refused = DiagnosticConformanceTests.notWellFormedUnderRFC8949
        var checked = 0
        for v in try VectorHarness.loadVectors() where v.roundtrip && !refused.contains(v.hex) {
            let value = try CBORValueDecoder().decode(VectorHarness.hexToBytes(v.hex)).value
            checked += 1
            for mode in [CBORValueEncoder.Mode.preferred, .deterministic] {
                XCTAssertEqual(VectorHarness.bytesToHex(try CBORValueEncoder(mode: mode).encode(value)), v.hex,
                               "\(v.hex) in \(mode)")
            }
            // The value from the decoded / diagnostic field encodes the same way.
            if let fromJSON = v.decoded?.cborValue {
                XCTAssertEqual(VectorHarness.bytesToHex(try CBORValueEncoder().encode(fromJSON)), v.hex)
            } else if let diagnostic = v.diagnostic {
                XCTAssertEqual(VectorHarness.bytesToHex(try CBORValueEncoder().encode(try CBORDiagnostic.read(diagnostic))),
                               v.hex)
            }
        }
        XCTAssertEqual(checked, 64)
    }

    func testOtherVectorsEncodeToTheirPreferredForm() throws {
        // The vectors not marked roundtrip use a longer float, an
        // indefinite length, or (bignums aside) both; preferred serialization
        // must give an equal value in a form no longer than the input.
        var checked = 0
        for v in try VectorHarness.loadVectors() where !v.roundtrip {
            let bytes = VectorHarness.hexToBytes(v.hex)
            let value = try CBORValueDecoder().decode(bytes).value
            checked += 1
            let preferred = try CBORValueEncoder(mode: .preferred).encode(value)
            XCTAssertNotEqual(preferred, bytes, v.hex)
            XCTAssertLessThanOrEqual(preferred.count, bytes.count, v.hex)
            XCTAssertEqual(try CBORValueDecoder().decode(preferred).value, value, v.hex)
            XCTAssertEqual(try CBORValueEncoder(mode: .preferred).encode(
                try CBORValueDecoder().decode(preferred).value), preferred, v.hex)
            if hasNaN(value) {
                XCTAssertEqual(preferred, [0xF9, 0x7E, 0x00], v.hex)
            }
            // Deterministic encoding may reorder map keys but is stable.
            let canonical = try CBORValueEncoder(mode: .deterministic).encode(value)
            XCTAssertEqual(canonical.count, preferred.count, v.hex)
            XCTAssertEqual(try CBORValueEncoder(mode: .deterministic).encode(
                try CBORValueDecoder().decode(canonical).value), canonical, v.hex)
        }
        XCTAssertEqual(checked, 17)
    }
}

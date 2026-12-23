import Foundation
import XCTest
@testable import CBOR

/// A seeded mutation fuzzer over the Appendix A vectors and random values.
/// Every mutated input must decode or fail with an error (never trap), the
/// stream decoder must agree with the bulk decoder item for item, anything
/// decoded must re-encode and decode to the same value, and the Codable,
/// tag and diagnostic layers must not trap on it either.
///
/// The suite runs a few hundred cases. For a longer run set
/// `CBOR_FUZZ_CASES` (and optionally `CBOR_FUZZ_SEED`), ideally with `-c release`.
final class FuzzTests: XCTestCase {

    private var caseCount: Int {
        ProcessInfo.processInfo.environment["CBOR_FUZZ_CASES"].flatMap(Int.init) ?? 300
    }
    private var seed: UInt64 {
        ProcessInfo.processInfo.environment["CBOR_FUZZ_SEED"].flatMap { UInt64($0) } ?? 0xF022
    }

    private func corpus() throws -> [[UInt8]] {
        var out = try VectorHarness.loadVectors().map { VectorHarness.hexToBytes($0.hex) }
        var rng = SeededRNG(seed: 99)
        for _ in 0..<40 { out.append(try CBORValueEncoder().encode(RandomValues.value(&rng))) }
        return out
    }

    private static let interestingBytes: [UInt8] = [
        0x00, 0x17, 0x18, 0x1B, 0x1C, 0x1F, 0x3B, 0x5B, 0x5F, 0x7B, 0x7F, 0x9B, 0x9F,
        0xBB, 0xBF, 0xC1, 0xDB, 0xF8, 0xF9, 0xFA, 0xFB, 0xFF, 0x80, 0xC3, 0xED, 0xEF,
    ]
    /// Byte runs that stress limits and text handling: deep nesting, a huge
    /// declared length, a surrogate, a byte order mark, a combining mark,
    /// non-ASCII digits, and an overlong form.
    private static let splices: [[UInt8]] = [
        [UInt8](repeating: 0x81, count: 150), [UInt8](repeating: 0xC1, count: 150),
        [UInt8](repeating: 0x9F, count: 150), [UInt8](repeating: 0xA1, count: 150),
        [0x1B, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
        [0x3B, 0x80, 0, 0, 0, 0, 0, 0, 0], [0x5B, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
        [0x63, 0xED, 0xA0, 0x80], [0x63, 0xEF, 0xBB, 0xBF], [0x63, 0x65, 0xCC, 0x81],
        [0x62, 0xD9, 0xA3], [0x62, 0xC0, 0xAF], [0x7F, 0x61, 0xC3, 0x61, 0xA9, 0xFF],
        [0xC4, 0x82, 0x01, 0x3B, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
        [0xC1, 0x3B, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
    ]

    private func mutate(_ input: [UInt8], _ rng: inout SeededRNG) -> [UInt8] {
        var b = input
        for _ in 0..<1 + rng.below(3) {
            switch rng.below(7) {
            case 0 where !b.isEmpty:
                b[rng.below(b.count)] ^= 1 << UInt8(rng.below(8))
            case 1 where !b.isEmpty:
                b[rng.below(b.count)] = rng.pick(Self.interestingBytes)
            case 2 where !b.isEmpty:
                b = Array(b.prefix(rng.below(b.count)))
            case 3 where !b.isEmpty:
                let i = rng.below(b.count), n = 1 + rng.below(min(16, b.count - i))
                b.insert(contentsOf: b[i..<i + n], at: rng.below(b.count + 1))
            case 4:
                b.insert(contentsOf: rng.pick(Self.splices), at: rng.below(b.count + 1))
            case 5 where !b.isEmpty:
                b.remove(at: rng.below(b.count))
            default:
                b.append(rng.pick(Self.interestingBytes))
            }
        }
        return b
    }

    /// Decode items back to back; the error kind, if any, ends the run.
    private func bulkItems(_ b: [UInt8]) -> ([CBORValue], CBORDecodingError.Kind?) {
        var items: [CBORValue] = [], pos = 0
        while pos < b.count {
            do { items.append(try CBORValueDecoder().decodeItem(&pos, b, depth: 0)) } catch {
                let kind = (error as? CBORDecodingError)?.kind
                return (items, kind == .lengthPastEnd ? .truncated : kind)
            }
        }
        return (items, nil)
    }

    private func streamItems(_ b: [UInt8], _ rng: inout SeededRNG) -> ([CBORValue], CBORDecodingError.Kind?) {
        var decoder = CBORStreamDecoder()
        var items: [CBORValue] = [], pos = 0
        do {
            while pos < b.count {
                let n = rng.chance(50) ? 1 : min(b.count - pos, 1 + rng.below(16))
                decoder.feed(Array(b[pos..<pos + n]))
                pos += n
                while let v = try decoder.next() { items.append(v) }
            }
            try decoder.finish()
        } catch {
            // No input here comes near the size limit, so this is a string whose
            // declared length does, which the stream need not wait for.
            let kind = (error as? CBORDecodingError)?.kind
            return (items, kind == .sizeLimitExceeded ? .truncated : kind)
        }
        return (items, nil)
    }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; intValue = nil }
        init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
    }
    private struct Keys: Decodable {
        init(from decoder: Decoder) throws { _ = try decoder.container(keyedBy: AnyKey.self).allKeys }
    }

    private func exerciseLayers(_ b: [UInt8], _ v: CBORValue) {
        _ = try? CBORDecoder().decode(Keys.self, from: b)
        _ = try? CBORDecoder().decode([String: Int].self, from: b)
        _ = try? CBORDecoder(keyStrategy: .byIntegerCodingKeys).decode([Int: Int64].self, from: b)
        _ = try? CBORDecoder().decode([Decimal].self, from: b)
        _ = try? CBORDecoder(dateDecodingStrategy: .tag1).decode(Date.self, from: b)
        _ = try? CBORDecoder().decode(Decimal.self, from: b)
        _ = (CBORTags.epoch(from: v), CBORTags.decimalFraction(from: v), CBORTags.bigfloat(from: v),
             CBORTags.encodedCBOR(from: v), CBORTags.dateTime(from: v))
    }

    func testMutatedInputs() throws {
        let seeds = try corpus()
        var rng = SeededRNG(seed: seed)
        var decoded = 0
        for i in 0..<caseCount {
            let input = mutate(rng.pick(seeds), &rng)
            let label = "case \(i) seed \(seed): \(VectorHarness.bytesToHex(input).prefix(120))"
            let bulk = bulkItems(input)
            let streamed = streamItems(input, &rng)
            XCTAssertEqual(streamed.0, bulk.0, label)
            XCTAssertEqual(streamed.1, bulk.1, label)
            for v in bulk.0 {
                decoded += 1
                for mode in [CBORValueEncoder.Mode.preferred, .deterministic] {
                    let enc = CBORValueEncoder(mode: mode)
                    guard let out = try? enc.encode(v) else { XCTFail("re-encode failed: \(label)"); continue }
                    let back = try? CBORValueDecoder().decode(out).value
                    if mode == .preferred { XCTAssertTrue(back.map { RandomValues.sameBytes($0, v) } ?? false, label) }
                    XCTAssertEqual(try? enc.encode(back ?? .null), out, label)
                }
                if let text = try? CBORDiagnostic.writeChecked(v), !RandomValues.hasPayloadNaN(v) {
                    XCTAssertTrue((try? CBORDiagnostic.read(text)).map { RandomValues.sameBytes($0, v) } ?? false, label)
                }
                exerciseLayers(Array(try CBORValueEncoder().encode(v)), v)
            }
            exerciseLayers(input, bulk.0.first ?? .null)
        }
        XCTAssertGreaterThan(decoded, caseCount / 4)
    }

    func testMutatedDiagnosticText() throws {
        var texts = try VectorHarness.loadVectors().compactMap(\.diagnostic)
        var rng = SeededRNG(seed: seed &+ 1)
        for _ in 0..<40 { texts.append(CBORDiagnostic.write(RandomValues.value(&rng))) }
        let pieces = ["[", "]", "{", "}", "(_ ", "_", "h'", "'", "\"", "\\u", "\\uD800", "\\uDBFF\\uDFFF",
                      "-", "1e999", "18446744073709551616", "\u{663}", "\u{301}", "\u{FEFF}", "NaN",
                      "simple(", "99999999999999999999(", String(repeating: "[", count: 300)]
        for _ in 0..<caseCount {
            var s = Array(rng.pick(texts).unicodeScalars)
            for _ in 0..<1 + rng.below(3) {
                let at = rng.below(s.count + 1)
                switch rng.below(3) {
                case 0 where !s.isEmpty: s.remove(at: min(at, s.count - 1))
                case 1: s = Array(s.prefix(at))
                default: s.insert(contentsOf: rng.pick(pieces).unicodeScalars, at: at)
                }
            }
            let text = String(String.UnicodeScalarView(s))
            if let v = try? CBORDiagnostic.read(text) {
                _ = try? CBORValueEncoder().encode(v)
                _ = CBORDiagnostic.write(v)
            }
        }
    }
}

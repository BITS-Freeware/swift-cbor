import XCTest
@testable import CBOR

/// Seeded property checks over random values (see `RandomValues`).
final class PropertyTests: XCTestCase {
    private let seeds: [UInt64] = [1, 0xC0FFEE, 0x5EED_CB0E]
    private let perSeed = 150

    /// decode(encode(v)) == v (text byte for byte) and re-encoding is stable,
    /// in both modes; deterministic output also passes an independent check
    /// of the RFC 8949 section 4.2.1 rules.
    func testEncodeDecodeRoundTrips() throws {
        let pref = CBORValueEncoder(mode: .preferred)
        let det = CBORValueEncoder(mode: .deterministic)
        let decoder = CBORValueDecoder()
        for seed in seeds {
            var rng = SeededRNG(seed: seed)
            for i in 0..<perSeed {
                let v = RandomValues.value(&rng)
                let where_ = "seed \(seed) case \(i)"
                let b = try pref.encode(v)
                let (back, end) = try decoder.decode(b)
                XCTAssertEqual(end, b.count, where_)
                XCTAssertTrue(RandomValues.sameBytes(back, v), where_)
                XCTAssertEqual(try pref.encode(back), b, where_)
                XCTAssertNil(CanonicalCheck.violation(b, keysSorted: false), where_)

                let d = try det.encode(v)
                let dBack = try decoder.decode(d).value
                XCTAssertEqual(try det.encode(dBack), d, where_)
                XCTAssertEqual(d.count, b.count, where_)
                XCTAssertNil(CanonicalCheck.violation(d, keysSorted: true), where_)
            }
        }
    }

    /// Diagnostic notation reads back what it writes.
    func testDiagnosticRoundTrips() throws {
        for seed in seeds {
            var rng = SeededRNG(seed: seed)
            for i in 0..<perSeed {
                let v = RandomValues.value(&rng)
                let text = try CBORDiagnostic.writeChecked(v)
                let back = try CBORDiagnostic.read(text)
                XCTAssertEqual(CBORDiagnostic.write(back), text, "seed \(seed) case \(i)")
                if !RandomValues.hasPayloadNaN(v) {
                    XCTAssertTrue(RandomValues.sameBytes(back, v), "seed \(seed) case \(i): \(text)")
                }
            }
        }
    }

    /// Several items back to back, fed in random chunk sizes, stream to the
    /// same items.
    func testStreamingMatchesBulk() throws {
        for seed in seeds {
            var rng = SeededRNG(seed: seed)
            for i in 0..<perSeed / 3 {
                let items = (0..<1 + rng.below(4)).map { _ in RandomValues.value(&rng) }
                var bytes: [UInt8] = []
                for it in items { bytes += try CBORValueEncoder().encode(it) }
                var decoder = CBORStreamDecoder()
                var got: [CBORValue] = []
                var pos = 0
                while pos < bytes.count {
                    let n = min(bytes.count - pos, 1 + rng.below(9))
                    decoder.feed(Array(bytes[pos..<pos + n]))
                    pos += n
                    while let v = try decoder.next() { got.append(v) }
                }
                try decoder.finish()
                XCTAssertEqual(got.count, items.count, "seed \(seed) case \(i)")
                XCTAssertTrue(zip(got, items).allSatisfy { RandomValues.sameBytes($0, $1) }, "seed \(seed) case \(i)")
            }
        }
    }

    private struct Record: Codable, Equatable {
        var ints: [Int]
        var wide: [Int64]
        var unsigned: [UInt64]
        var doubles: [Double]
        var names: [String: Int]
        var flag: Bool?
    }

    /// Codable values round-trip, integers at their extremes included.
    func testCodableRoundTrips() throws {
        var rng = SeededRNG(seed: 42)
        for _ in 0..<100 {
            func signed() -> Int64 {
                let u = RandomValues.integer(&rng)
                return rng.chance(50) ? Int64(bitPattern: u) : Int64(truncatingIfNeeded: u >> 1)
            }
            let record = Record(
                ints: (0..<rng.below(4)).map { _ in Int(signed()) },
                wide: [Int64.min, Int64.max] + (0..<rng.below(3)).map { _ in signed() },
                unsigned: (0..<rng.below(4)).map { _ in RandomValues.integer(&rng) },
                doubles: (0..<rng.below(4)).map { _ in Double(bitPattern: rng.next() & ~(0x7FF << 52)) },
                names: Dictionary((0..<rng.below(4)).map { _ in (RandomValues.text(&rng), Int(signed())) },
                                  uniquingKeysWith: { a, _ in a }),
                flag: rng.chance(50) ? nil : rng.chance(50))
            let bytes = try CBOREncoder().encode(record)
            XCTAssertEqual(try CBORDecoder().decode(Record.self, from: bytes), record)
        }
    }
}

/// An independent check of encoded bytes against RFC 8949 section 4.2.1:
/// shortest heads, definite lengths, shortest floats that keep the value,
/// and (optionally) map keys in strictly increasing bytewise order.
enum CanonicalCheck {
    static func violation(_ bytes: [UInt8], keysSorted: Bool) -> String? {
        var pos = 0
        let problem = item(bytes, &pos, keysSorted)
        if problem == nil && pos != bytes.count { return "trailing bytes" }
        return problem
    }

    private static func head(_ b: [UInt8], _ pos: inout Int) -> (major: UInt8, ai: UInt8, arg: UInt64) {
        let major = b[pos] >> 5, ai = b[pos] & 0x1F
        pos += 1
        let size = ai < 24 ? 0 : 1 << Int(ai - 24)
        var arg = UInt64(ai < 24 ? ai : 0)
        for _ in 0..<size { arg = arg << 8 | UInt64(b[pos]); pos += 1 }
        return (major, ai, arg)
    }

    private static func item(_ b: [UInt8], _ pos: inout Int, _ sorted: Bool) -> String? {
        let start = pos
        let (major, ai, arg) = head(b, &pos)
        if ai == 31 { return "indefinite length at \(start)" }
        if major == 7 {
            switch ai {
            case 25:
                return nil
            case 26:
                let f = Float32(bitPattern: UInt32(arg))
                let h = Float16(f)
                let fits = f.isNaN ? Double(h).bitPattern == Double(f).bitPattern : Float32(h) == f
                return fits ? "single that fits in half at \(start)" : nil
            case 27:
                let d = Double(bitPattern: arg)
                let s = Float32(d)
                let fits = d.isNaN ? Double(s).bitPattern == d.bitPattern : Double(s) == d
                return fits ? "double that fits in single at \(start)" : nil
            default:
                break
            }
        }
        let shortest: UInt8 = arg < 24 ? UInt8(arg) : arg <= 0xFF ? 24 : arg <= 0xFFFF ? 25 : arg <= 0xFFFF_FFFF ? 26 : 27
        if major != 7 && ai != shortest { return "long head at \(start)" }
        switch major {
        case 2, 3: pos += Int(arg)
        case 4:
            for _ in 0..<arg { if let p = item(b, &pos, sorted) { return p } }
        case 5:
            var previous: [UInt8]?
            for _ in 0..<arg {
                let keyStart = pos
                if let p = item(b, &pos, sorted) { return p }
                let key = Array(b[keyStart..<pos])
                if sorted, let prev = previous, !prev.lexicographicallyPrecedes(key) {
                    return "map key out of order at \(keyStart)"
                }
                previous = key
                if let p = item(b, &pos, sorted) { return p }
            }
        case 6: return item(b, &pos, sorted)
        default: break
        }
        return nil
    }
}

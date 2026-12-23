@testable import CBOR

/// A small seeded PRNG (SplitMix64) so the property and fuzz tests are
/// reproducible without Foundation randomness.
struct SeededRNG {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ a: [T]) -> T { a[below(a.count)] }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}

/// Random `CBORValue`s that cover the whole data model, weighted toward edges:
/// integer width boundaries, NaN payloads, odd Unicode and nesting.
enum RandomValues {
    static let edgeIntegers: [UInt64] = [
        0, 1, 23, 24, 255, 256, 65_535, 65_536, 4_294_967_295, 4_294_967_296,
        UInt64(Int.max) - 1, UInt64(Int.max), UInt64(Int.max) + 1, UInt64.max - 1, UInt64.max,
    ]

    /// Scalars that have tripped up text handling elsewhere: a byte order
    /// mark, combining marks, non-ASCII digits, line/paragraph separators,
    /// escapes, and the edges of each UTF-8 length.
    static let scalars: [Unicode.Scalar] = [
        "a", "Z", "0", " ", "\"", "\\", "\n", "\t", "\u{0}", "\u{1F}", "\u{7F}", "\u{80}",
        "\u{E9}", "\u{301}", "\u{FEFF}", "\u{663}", "\u{FF19}", "\u{2028}", "\u{7FF}",
        "\u{800}", "\u{FFFD}", "\u{FFFF}", "\u{10000}", "\u{1F600}", "\u{10FFFF}",
    ]

    static func integer(_ rng: inout SeededRNG) -> UInt64 {
        if rng.chance(50) { return rng.pick(edgeIntegers) }
        return rng.next() >> UInt64(rng.below(64))
    }

    static func text(_ rng: inout SeededRNG) -> String {
        var s = String.UnicodeScalarView()
        for _ in 0..<rng.below(12) { s.append(rng.pick(scalars)) }
        return String(s)
    }

    static func float(_ rng: inout SeededRNG) -> CBORValue {
        switch rng.below(6) {
        case 0: return .half(Float16(bitPattern: UInt16(truncatingIfNeeded: rng.next())))
        case 1: return .single(Float32(bitPattern: UInt32(truncatingIfNeeded: rng.next())))
        case 2: return .double(Double(bitPattern: rng.next()))
        case 3: return .double(Double(bitPattern: 0x7FF0_0000_0000_0000 | (rng.next() >> 12)
                                      | (rng.chance(50) ? 1 << 63 : 0)))   // NaN or infinity
        default:
            return .double(rng.pick([0.0, -0.0, 1.0, -1.5, 65504.0, 65505.0, 1.0e-7, 0.1, 1.0e300,
                                     5.960464477539063e-8, .infinity, -.infinity, .nan,
                                     .leastNonzeroMagnitude, .greatestFiniteMagnitude]))
        }
    }

    static func value(_ rng: inout SeededRNG, depth: Int = 0, maxDepth: Int = 4) -> CBORValue {
        let leafOnly = depth >= maxDepth
        switch rng.below(leafOnly ? 9 : 12) {
        case 0: return .uint(integer(&rng))
        case 1: return .negint(integer(&rng))
        case 2: return .bytes((0..<rng.below(20)).map { _ in UInt8(truncatingIfNeeded: rng.next()) })
        case 3, 4: return .text(text(&rng))
        case 5:
            let s = UInt8(rng.below(244))
            return .simple(s < 20 ? s : s + 12)    // 0...19, 32...255
        case 6: return rng.pick([.falseValue, .trueValue, .null, .undefined])
        case 7, 8: return float(&rng)
        case 9:
            return .array((0..<rng.below(5)).map { _ in value(&rng, depth: depth + 1, maxDepth: maxDepth) })
        case 10:
            // Keys are kept unique by their encoding, as RFC 8949 section
            // 5.6 requires of a valid map.
            var seen = Set<[UInt8]>()
            var entries: [(key: CBORValue, value: CBORValue)] = []
            for _ in 0..<rng.below(5) {
                let key = value(&rng, depth: depth + 1, maxDepth: maxDepth)
                guard let k = try? CBORValueEncoder().encode(key), seen.insert(k).inserted else { continue }
                entries.append((key: key, value: value(&rng, depth: depth + 1, maxDepth: maxDepth)))
            }
            return .map(entries)
        default:
            return .tag(integer(&rng), value(&rng, depth: depth + 1, maxDepth: maxDepth))
        }
    }

    /// Whether `v` holds a NaN other than the default quiet NaN (any sign).
    /// Diagnostic notation writes every NaN as `NaN`, so those cannot
    /// round-trip through it.
    static func hasPayloadNaN(_ v: CBORValue) -> Bool {
        switch v {
        case .half(let h): return h.isNaN && h.bitPattern & 0x7FFF != 0x7E00
        case .single(let f): return f.isNaN && f.bitPattern & 0x7FFF_FFFF != 0x7FC0_0000
        case .double(let d): return d.isNaN && d.bitPattern & 0x7FFF_FFFF_FFFF_FFFF != 0x7FF8_0000_0000_0000
        case .array(let a): return a.contains(where: hasPayloadNaN)
        case .map(let m): return m.contains { hasPayloadNaN($0.key) || hasPayloadNaN($0.value) }
        case .tag(_, let c): return hasPayloadNaN(c)
        default: return false
        }
    }

    /// Equality that also compares text strings byte for byte (`CBORValue`'s
    /// `==` follows `String`, which treats canonically equivalent text as equal).
    static func sameBytes(_ a: CBORValue, _ b: CBORValue) -> Bool {
        switch (a, b) {
        case (.text(let x), .text(let y)): return Array(x.utf8) == Array(y.utf8)
        case (.array(let x), .array(let y)):
            return x.count == y.count && zip(x, y).allSatisfy { sameBytes($0, $1) }
        case (.map(let x), .map(let y)):
            return x.count == y.count && zip(x, y).allSatisfy { sameBytes($0.key, $1.key) && sameBytes($0.value, $1.value) }
        case (.tag(let m, let x), .tag(let n, let y)): return m == n && sameBytes(x, y)
        default: return a == b
        }
    }
}

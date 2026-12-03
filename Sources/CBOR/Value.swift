import Foundation

/// A CBOR data-model value, per RFC 8949 section 3.
///
/// Negative integers are stored as the encoded magnitude `n`, where the
/// mathematical value is `-(n + 1)`. This covers the full directly-encodable
/// range -1 ... -(2^64). Values below that (e.g. the tag 3 bignum
/// `c349010000000000000000`) are represented as `.tag(3, .uint(2^64))`, not
/// as a plain negative integer.
public indirect enum Value: Sendable {
    /// A non-negative integer, 0 ... 2^64 - 1.
    case uint(UInt64)
    /// A negative integer, stored as the encoded magnitude `n`; the value
    /// is `-(n + 1)`, ranging -1 ... -(2^64).
    case negint(UInt64)
    /// A byte string.
    case bytes([UInt8])
    /// A text string (UTF-8).
    case text(String)
    /// An array, in order.
    case array([Value])
    /// A map, keys in order.
    case map([(key: Value, value: Value)])
    /// A tag.
    case tag(UInt64, Value)
    /// A simple value (0...21, 23...255).
    case simple(UInt8)
    case falseValue
    case trueValue
    case null
    case undefined
    /// A 16-bit float.
    case half(Float16)
    /// A 32-bit float.
    case single(Float32)
    /// A 64-bit float.
    case double(Double)
}

// MARK: - Float helpers (RFC 8949 §3.3.2)

/// Convert a float Value to Double, or nil if not a float.
/// Every Float16 and Float32 value is exactly representable as a Double.
private func toDouble(_ v: Value) -> Double? {
    switch v {
    case .half(let a): return Double(a)
    case .single(let a): return Double(a)
    case .double(let a): return a
    default: return nil
    }
}

/// If `v` is a NaN float, return its significand zero-extended to 64 bits
/// per RFC 8949 §3.3.2; otherwise return nil.
private func nanSignificand64(_ v: Value) -> UInt64? {
    switch v {
    case .half(let a) where a.isNaN:
        return (UInt64(a.bitPattern) & 0x3FF) << 54
    case .single(let a) where a.isNaN:
        return (UInt64(a.bitPattern) & 0x7FFFFF) << 41
    case .double(let a) where a.isNaN:
        return (a.bitPattern & 0xFFFFFFFFFFFFF) << 12
    default:
        return nil
    }
}

/// Normalize a Double's bit pattern so that -0.0 and 0.0 produce the same value.
private func normalizedDoubleBits(_ d: Double) -> UInt64 {
    d == 0 ? 0 : d.bitPattern
}

// MARK: - Equatable

extension Value: Equatable {
    public static func == (lhs: Value, rhs: Value) -> Bool {
        switch (lhs, rhs) {
        case (.uint(let a), .uint(let b)): return a == b
        case (.negint(let a), .negint(let b)): return a == b
        case (.bytes(let a), .bytes(let b)): return a == b
        case (.text(let a), .text(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.map(let a), .map(let b)):
            guard a.count == b.count else { return false }
            for (x, y) in zip(a, b) where x.key != y.key || x.value != y.value { return false }
            return true
        case (.tag(let ta, let va), .tag(let tb, let vb)): return ta == tb && va == vb
        case (.simple(let a), .simple(let b)): return a == b
        case (.falseValue, .falseValue): return true
        case (.trueValue, .trueValue): return true
        case (.null, .null): return true
        case (.undefined, .undefined): return true
        default:
            // Cross-precision float comparison: any float case vs any float case.
            // Per RFC 8949 §3.3.2, all floats (half, single, double) are in the
            // same numeric group and are equal if numerically equal.
            guard toDouble(lhs) != nil, toDouble(rhs) != nil else { return false }
            let lNaN = nanSignificand64(lhs)
            let rNaN = nanSignificand64(rhs)
            if lNaN != nil && rNaN != nil {
                return lNaN == rNaN
            }
            if lNaN != nil || rNaN != nil {
                return false // one is NaN, the other is not
            }
            return toDouble(lhs)! == toDouble(rhs)!
        }
    }
}

// MARK: - Hashable

extension Value: Hashable {
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .uint(let a): hasher.combine(0); hasher.combine(a)
        case .negint(let a): hasher.combine(1); hasher.combine(a)
        case .bytes(let a): hasher.combine(2); hasher.combine(a)
        case .text(let a): hasher.combine(3); hasher.combine(a)
        case .array(let a): hasher.combine(4); hasher.combine(a)
        case .map(let a): hasher.combine(5); for e in a { hasher.combine(e.key); hasher.combine(e.value) }
        case .tag(let t, let v): hasher.combine(6); hasher.combine(t); hasher.combine(v)
        case .simple(let a): hasher.combine(7); hasher.combine(a)
        case .falseValue: hasher.combine(8)
        case .trueValue: hasher.combine(9)
        case .null: hasher.combine(10)
        case .undefined: hasher.combine(11)
        case .half, .single, .double:
            // Canonical float hash: consistent with cross-precision equality.
            // NaN: hash the zero-extended 64-bit significand.
            // Non-NaN: hash the normalized Double bit pattern (-0.0 == 0.0).
            if let sig = nanSignificand64(self) {
                hasher.combine(12)
                hasher.combine(sig)
            } else {
                hasher.combine(12)
                hasher.combine(normalizedDoubleBits(toDouble(self)!))
            }
        }
    }
}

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
        case (.half(let a), .half(let b)): return a == b
        case (.single(let a), .single(let b)): return a == b
        case (.double(let a), .double(let b)): return a == b
        default: return false
        }
    }
}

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
        case .half(let a): hasher.combine(12); hasher.combine(a)
        case .single(let a): hasher.combine(13); hasher.combine(a)
        case .double(let a): hasher.combine(14); hasher.combine(a)
        }
    }
}

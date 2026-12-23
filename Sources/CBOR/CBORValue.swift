import Foundation

/// A CBOR data-model value, per RFC 8949 section 3.
///
/// Negative integers are stored as the encoded argument `n`, where the
/// mathematical value is `-(n + 1)`. This covers the full directly-encodable
/// range -1 ... -(2^64). Integers outside -(2^64) ..< 2^64 are bignums, a byte
/// string in tag 2 or 3: `c349010000000000000000` is
/// `.tag(3, .bytes([1, 0, 0, 0, 0, 0, 0, 0, 0]))`.
///
/// Equality is the one RFC 8949 section 5.6.1 defines for map keys: numbers
/// are equal if they are of the same kind and numerically equal, whatever
/// their width; text is compared byte by byte; maps are equal if they have
/// the same entries in any order.
public enum CBORValue: Sendable {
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
    case array([CBORValue])
    /// A map. The order of the entries is kept, but does not count for equality.
    case map([(key: CBORValue, value: CBORValue)])
    /// A tag.
    indirect case tag(UInt64, CBORValue)
    /// A simple value (0...19, 32...255). 20...23 have a case of their own,
    /// to which `.simple(20)` to `.simple(23)` are equal.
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

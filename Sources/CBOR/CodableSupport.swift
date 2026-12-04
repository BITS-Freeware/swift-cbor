import Foundation

/// Errors thrown by the `Codable` layer (`CBOREncoder` / `CBORDecoder`).
public struct CBORCodableError: Error, Sendable, CustomStringConvertible {
    public enum Kind: Equatable, Sendable {
        /// The CBOR value is not the type the Swift type asked for.
        case typeMismatch(String)
        /// A requested key or index was not present.
        case valueNotFound
        /// A value could not be interpreted as a `Date`.
        case invalidDate
        /// A value could not be interpreted as a `Decimal`.
        case invalidDecimal
        /// A `Decimal`'s significand exceeds 64 bits, which a CBOR tag 4
        /// decimal fraction cannot represent exactly.
        case decimalTooLarge
        /// A value could not be interpreted as `Data`.
        case invalidData
    }

    public let kind: Kind
    public let codingPath: [String]

    public init(kind: Kind, codingPath: [String]) {
        self.kind = kind
        self.codingPath = codingPath
    }

    public var description: String {
        let path = codingPath.isEmpty ? "" : " (at \(codingPath.joined(separator: ".")))"
        switch kind {
        case .typeMismatch(let t): return "CBOR type mismatch: expected \(t)\(path)"
        case .valueNotFound: return "CBOR value not found\(path)"
        case .invalidDate: return "CBOR value is not a valid Date\(path)"
        case .invalidDecimal: return "CBOR value is not a valid Decimal\(path)"
        case .decimalTooLarge: return "Decimal significand exceeds 64 bits; not representable as a CBOR decimal fraction\(path)"
        case .invalidData: return "CBOR value is not a valid Data\(path)"
        }
    }
}

/// A mutable node used while building a CBOR value tree during encoding.
/// Exactly one of `scalar`, `map`, or `array` is set once encoding completes.
final class Node {
    var scalar: Value?
    var map: [(key: Value, value: Node)]?
    var array: [Node]?

    init() {}
    init(scalar: Value) { self.scalar = scalar }

    /// Produce the finished `Value` for this node and its subtree.
    func resolve() throws -> Value {
        if let s = scalar { return s }
        if let m = map {
            var out: [(key: Value, value: Value)] = []
            out.reserveCapacity(m.count)
            for (k, v) in m { out.append((k, try v.resolve())) }
            return .map(out)
        }
        if let a = array {
            var out: [Value] = []
            out.reserveCapacity(a.count)
            for n in a { out.append(try n.resolve()) }
            return .array(out)
        }
        // A node that was never written to (a no-op encode) is treated as null.
        return .null
    }
}

// MARK: - Integer <-> Value

/// An `Int` as a CBOR value (`.uint` if non-negative, `.negint` otherwise).
func intAsValue(_ i: Int) -> Value {
    if i >= 0 { return .uint(UInt64(i)) }
    // value = -(n + 1) = i, so n = -i - 1. For i < 0, -i is positive and fits
    // in UInt64; only Int.min needs the explicit 2^63 - 1.
    let n: UInt64
    if i == Int.min { n = (1 << 63) - 1 } else { n = UInt64(-i) - 1 }
    return .negint(n)
}

/// A CBOR value as an `Int`, if it is an integer that fits in `Int`.
func valueAsInt(_ v: Value) -> Int? {
    switch v {
    case .uint(let u):
        return Int(exactly: u)
    case .negint(let n):
        // value = -(n + 1). n == UInt64.max is -2^64, which does not fit in Int.
        guard n != UInt64.max else { return nil }
        let magnitude = n + 1
        guard magnitude <= UInt64(Int.max) else { return nil }
        return -Int(magnitude)
    default:
        return nil
    }
}

/// A CBOR number (integer or float) as a `Double`, or nil if not a number.
func numberAsDouble(_ v: Value) -> Double? {
    switch v {
    case .uint(let u):
        return Double(u)
    case .negint(let n):
        if n == UInt64.max { return -18446744073709551616.0 } // -2^64
        return -Double(n + 1)
    case .half(let a):
        return Double(a)
    case .single(let a):
        return Double(a)
    case .double(let a):
        return a
    default:
        return nil
    }
}

// MARK: - Date

/// Format a `Date` as an RFC 3339 / ISO 8601 UTC string with millisecond
/// precision. A fixed format and UTC time zone keep this deterministic across
/// platforms.
func iso8601String(from date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    return f.string(from: date)
}

/// Parse an RFC 3339 / ISO 8601 UTC string into a `Date`.
func dateFromISO8601(_ s: String) throws -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    guard let d = f.date(from: s) else {
        throw CBORCodableError(kind: .invalidDate, codingPath: [])
    }
    return d
}

/// A CBOR value as a `Date`, per the given strategy.
func valueAsDate(_ v: Value, strategy: CBORDecoder.DateDecodingStrategy) throws -> Date {
    switch strategy {
    case .tag0:
        guard case .tag(let n, .text(let s)) = v, n == Tags.dateTime else {
            throw CBORCodableError(kind: .invalidDate, codingPath: [])
        }
        return try dateFromISO8601(s)
    case .tag1:
        guard case .tag(let n, let content) = v, n == Tags.epoch,
              let d = numberAsDouble(content) else {
            throw CBORCodableError(kind: .invalidDate, codingPath: [])
        }
        return Date(timeIntervalSince1970: d)
    case .plain:
        guard let d = numberAsDouble(v) else {
            throw CBORCodableError(kind: .invalidDate, codingPath: [])
        }
        return Date(timeIntervalSinceReferenceDate: d)
    }
}

// MARK: - Decimal

/// A `Decimal` as a tag 4 decimal fraction `[mantissa, exponent]`, where the
/// value is `mantissa * 10^exponent`. The mantissa is signed (carries the sign).
///
/// Uses `Decimal.description` (always a plain decimal string, never scientific
/// notation) so it is portable to both Apple Foundation and
/// swift-corelibs-foundation.
func decimalAsValue(_ d: Decimal) throws -> Value {
    let text = d.description
    var body = text
    var negative = false
    if body.hasPrefix("-") {
        negative = true
        body.removeFirst()
    }
    // Split on the decimal point. `frac` may be empty for whole numbers.
    let parts = body.split(separator: ".", omittingEmptySubsequences: false)
    let intPart = parts.first ?? ""
    let fracPart = parts.count > 1 ? parts[1] : ""
    // The value is (intPart + fracPart) * 10^(-fracPart.count).
    let digits = intPart + fracPart
    guard let mag = UInt64(digits) else {
        throw CBORCodableError(kind: .decimalTooLarge, codingPath: [])
    }
    // A negative value needs the magnitude to fit in Int64 (so it negates).
    if negative, mag > UInt64(Int64.max) {
        throw CBORCodableError(kind: .decimalTooLarge, codingPath: [])
    }
    let m: Int64 = negative ? -Int64(mag) : Int64(mag)
    let e = -fracPart.count
    return .tag(Tags.decimalFraction,
                .array([intAsValue(Int(m)), intAsValue(e)]))
}

/// A tag 4 decimal fraction as a `Decimal`. The value is `mantissa * 10^exponent`,
/// reconstructed exactly (no `Double` round-trip).
func valueAsDecimal(_ v: Value) throws -> Decimal {
    guard case .tag(let n, .array(let a)) = v, n == Tags.decimalFraction, a.count == 2,
          let m = valueAsInt(a[0]), let e = valueAsInt(a[1]),
          let m64 = Int64(exactly: m), let e16 = Int16(exactly: e) else {
        throw CBORCodableError(kind: .invalidDecimal, codingPath: [])
    }
    // Absolute value of the mantissa as an unsigned, so `Int.min` is safe.
    // `UInt64(bitPattern: m64)` is the two's-complement magnitude (2^64 + m64
    // for negative m64); wrapping `0 &-` recovers the true magnitude without
    // the non-wrapping `-` trapping on underflow.
    let negative = m64 < 0
    let mAbs: UInt64 = negative ? (0 &- UInt64(bitPattern: m64)) : UInt64(m64)
    let digits = String(mAbs)
    let exp = Int(e16)
    var body: String
    if exp >= 0 {
        body = digits + String(repeating: "0", count: exp)
    } else if -exp >= digits.count {
        body = "0." + String(repeating: "0", count: -exp - digits.count) + digits
    } else {
        let split = digits.count + exp
        body = String(digits.prefix(split)) + "." + String(digits.suffix(-exp))
    }
    let text = (negative ? "-" : "") + body
    guard let d = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
        throw CBORCodableError(kind: .invalidDecimal, codingPath: [])
    }
    return d
}

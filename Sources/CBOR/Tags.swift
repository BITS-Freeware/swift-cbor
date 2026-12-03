import Foundation

/// Typed helpers for the tags RFC 8949 defines.
///
/// Each tag gets a construction helper (typed input -> `Value`) and an
/// extraction helper (`Value` -> typed output, `nil` if the value is not a
/// well-formed instance of that tag). Unknown tags are untouched: they are
/// just `.tag(n, content)` values and pass through the encoder/decoder as-is.
public enum Tags {
    // MARK: - Tag numbers

    public static let dateTime: UInt64 = 0
    public static let epoch: UInt64 = 1
    public static let bignumPositive: UInt64 = 2
    public static let bignumNegative: UInt64 = 3
    public static let decimalFraction: UInt64 = 4
    public static let bigfloat: UInt64 = 5
    public static let expectedBytes: UInt64 = 21
    public static let expectedText: UInt64 = 22
    public static let expectedArray: UInt64 = 23
    public static let encodedCBOR: UInt64 = 24
    public static let uri: UInt64 = 32
    public static let base64url: UInt64 = 33
    public static let base64: UInt64 = 34
    public static let selfDescribed: UInt64 = 55799

    // MARK: - Tag 0: date/time string (RFC 3339)

    public static func dateTime(_ s: String) -> Value { .tag(dateTime, .text(s)) }
    public static func dateTime(from v: Value) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == dateTime else { return nil }
        return s
    }

    // MARK: - Tag 1: epoch time (seconds since 1970-01-01)

    /// The content is a number (integer or float) of seconds.
    public static func epoch(_ seconds: Double) -> Value { .tag(epoch, .double(seconds)) }
    public static func epoch(from v: Value) -> Double? {
        guard case .tag(let n, let c) = v, n == epoch else { return nil }
        return numberAsDouble(c)
    }

    // MARK: - Tags 2, 3: bignums

    /// A positive bignum: the content is a big-endian byte string.
    public static func bignumPositive(_ magnitude: [UInt8]) -> Value {
        .tag(bignumPositive, .bytes(magnitude))
    }
    /// A negative bignum: the content is a big-endian byte string giving the
    /// magnitude of the value's absolute value (the value is -(2^k - m)).
    public static func bignumNegative(_ magnitude: [UInt8]) -> Value {
        .tag(bignumNegative, .bytes(magnitude))
    }
    public static func bignumPositive(from v: Value) -> [UInt8]? {
        guard case .tag(let n, .bytes(let b)) = v, n == bignumPositive else { return nil }
        return b
    }
    public static func bignumNegative(from v: Value) -> [UInt8]? {
        guard case .tag(let n, .bytes(let b)) = v, n == bignumNegative else { return nil }
        return b
    }

    // MARK: - Tags 4, 5: decimal fraction and bigfloat

    /// Tag 4: a decimal fraction. Content is `[numerator, exponent]` where the
    /// value is `numerator * 10^exponent`.
    public static func decimalFraction(_ numerator: Value, _ exponent: Int) -> Value {
        .tag(decimalFraction, .array([numerator, intAsValue(exponent)]))
    }
    /// Tag 5: a bigfloat. Content is `[mantissa, exponent]` where the value is
    /// `mantissa * 2^exponent`.
    public static func bigfloat(_ mantissa: Value, _ exponent: Int) -> Value {
        .tag(bigfloat, .array([mantissa, intAsValue(exponent)]))
    }
    public static func decimalFraction(from v: Value) -> (numerator: Value, exponent: Int)? {
        pair(from: v, tag: decimalFraction)
    }
    public static func bigfloat(from v: Value) -> (mantissa: Value, exponent: Int)? {
        pair(from: v, tag: bigfloat)
    }

    // MARK: - Tags 21, 22, 23: expected encodings

    public static func expectedBytes(_ b: [UInt8]) -> Value { .tag(expectedBytes, .bytes(b)) }
    public static func expectedText(_ s: String) -> Value { .tag(expectedText, .text(s)) }
    public static func expectedArray(_ a: [Value]) -> Value { .tag(expectedArray, .array(a)) }
    public static func expectedBytes(from v: Value) -> [UInt8]? {
        guard case .tag(let n, .bytes(let b)) = v, n == expectedBytes else { return nil }
        return b
    }
    public static func expectedText(from v: Value) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == expectedText else { return nil }
        return s
    }
    public static func expectedArray(from v: Value) -> [Value]? {
        guard case .tag(let n, .array(let a)) = v, n == expectedArray else { return nil }
        return a
    }

    // MARK: - Tag 24: encoded CBOR

    /// The content is a byte string holding a valid CBOR encoding.
    public static func encodedCBOR(_ v: Value) -> Value {
        .tag(encodedCBOR, .bytes((try? CBORValueEncoder().encode(v)) ?? []))
    }
    public static func encodedCBOR(from v: Value) -> Value? {
        guard case .tag(let n, .bytes(let b)) = v, n == encodedCBOR else { return nil }
        return (try? CBORValueDecoder().decode(b))?.value
    }

    // MARK: - Tag 32: URI

    public static func uri(_ s: String) -> Value { .tag(uri, .text(s)) }
    public static func uri(from v: Value) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == uri else { return nil }
        return s
    }

    // MARK: - Tags 33, 34: base64url / base64

    public static func base64url(_ s: String) -> Value { .tag(base64url, .text(s)) }
    public static func base64(_ s: String) -> Value { .tag(base64, .text(s)) }
    public static func base64url(from v: Value) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == base64url else { return nil }
        return s
    }
    public static func base64(from v: Value) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == base64 else { return nil }
        return s
    }

    // MARK: - Tag 55799: self-described CBOR prefix

    public static func selfDescribed(_ v: Value) -> Value { .tag(selfDescribed, v) }
    public static func selfDescribed(from v: Value) -> Value? {
        guard case .tag(let n, let c) = v, n == selfDescribed else { return nil }
        return c
    }

    // MARK: - Private helpers

    /// Unwrap a tag whose content is a two-element array `[a, int]`.
    private static func pair(from v: Value, tag: UInt64) -> (Value, Int)? {
        guard case .tag(let n, .array(let a)) = v, n == tag, a.count == 2 else { return nil }
        guard let exp = intFromValue(a[1]) else { return nil }
        return (a[0], exp)
    }

    /// Convert a number Value (uint, negint, or float) to Double.
    private static func numberAsDouble(_ v: Value) -> Double? {
        switch v {
        case .uint(let u): return Double(u)
        case .negint(let n): return -Double(n + 1)
        case .half(let a): return Double(a)
        case .single(let a): return Double(a)
        case .double(let a): return a
        default: return nil
        }
    }

    /// An Int as a CBOR value (uint if non-negative, negint otherwise).
    private static func intAsValue(_ i: Int) -> Value {
        i >= 0 ? .uint(UInt64(i)) : .negint(UInt64(-i - 1))
    }

    /// A CBOR value as an Int, if it is an integer in range.
    private static func intFromValue(_ v: Value) -> Int? {
        switch v {
        case .uint(let u): return Int(exactly: u)
        case .negint(let n):
            // value = -(n + 1)
            if n + 1 > UInt64.max { return nil }
            let m = n + 1
            guard m <= UInt64(Int.max) else { return nil }
            return -Int(m)
        default: return nil
        }
    }
}

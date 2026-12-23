import Foundation

/// Typed helpers for the tags RFC 8949 defines.
///
/// Each tag gets a construction helper (typed input -> `CBORValue`) and an
/// extraction helper (`CBORValue` -> typed output, `nil` if the value is not a
/// well-formed instance of that tag). Unknown tags are untouched: they are
/// just `.tag(n, content)` values and pass through the encoder/decoder as-is.
public enum CBORTags {
    // MARK: - Tag numbers

    public static let dateTime: UInt64 = 0
    public static let epoch: UInt64 = 1
    public static let bignumPositive: UInt64 = 2
    public static let bignumNegative: UInt64 = 3
    public static let decimalFraction: UInt64 = 4
    public static let bigfloat: UInt64 = 5
    public static let expectedBase64URL: UInt64 = 21
    public static let expectedBase64: UInt64 = 22
    public static let expectedBase16: UInt64 = 23
    public static let encodedCBOR: UInt64 = 24
    public static let uri: UInt64 = 32
    public static let base64url: UInt64 = 33
    public static let base64: UInt64 = 34
    public static let mimeMessage: UInt64 = 36
    public static let selfDescribed: UInt64 = 55799

    // MARK: - Tag 0: date/time string (RFC 3339)

    public static func dateTime(_ s: String) -> CBORValue { .tag(dateTime, .text(s)) }
    public static func dateTime(from v: CBORValue) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == dateTime else { return nil }
        return s
    }

    // MARK: - Tag 1: epoch time (seconds since 1970-01-01)

    /// The content is a number (integer or float) of seconds.
    public static func epoch(_ seconds: Double) -> CBORValue { .tag(epoch, .double(seconds)) }
    public static func epoch(from v: CBORValue) -> Double? {
        guard case .tag(let n, let c) = v, n == epoch else { return nil }
        return numberAsDouble(c)
    }

    // MARK: - Tags 2, 3: bignums

    /// A positive bignum: the content is a big-endian byte string.
    public static func bignumPositive(_ magnitude: [UInt8]) -> CBORValue {
        .tag(bignumPositive, .bytes(magnitude))
    }
    /// A negative bignum: the content is `n` as a big-endian byte string, where
    /// the value is `-1 - n`, as for a plain negative integer.
    public static func bignumNegative(_ magnitude: [UInt8]) -> CBORValue {
        .tag(bignumNegative, .bytes(magnitude))
    }
    public static func bignumPositive(from v: CBORValue) -> [UInt8]? {
        guard case .tag(let n, .bytes(let b)) = v, n == bignumPositive else { return nil }
        return b
    }
    public static func bignumNegative(from v: CBORValue) -> [UInt8]? {
        guard case .tag(let n, .bytes(let b)) = v, n == bignumNegative else { return nil }
        return b
    }

    // MARK: - Tags 4, 5: decimal fraction and bigfloat

    /// Tag 4: a decimal fraction. The value is `numerator * 10^exponent`, and
    /// the content is `[exponent, numerator]`. The numerator is an integer or
    /// a bignum.
    public static func decimalFraction(_ numerator: CBORValue, _ exponent: Int) -> CBORValue {
        .tag(decimalFraction, .array([integerValue(exponent), numerator]))
    }
    /// Tag 5: a bigfloat. The value is `mantissa * 2^exponent`, and the content
    /// is `[exponent, mantissa]`. The mantissa is an integer or a bignum.
    public static func bigfloat(_ mantissa: CBORValue, _ exponent: Int) -> CBORValue {
        .tag(bigfloat, .array([integerValue(exponent), mantissa]))
    }
    public static func decimalFraction(from v: CBORValue) -> (numerator: CBORValue, exponent: Int)? {
        pair(from: v, tag: decimalFraction)
    }
    public static func bigfloat(from v: CBORValue) -> (mantissa: CBORValue, exponent: Int)? {
        pair(from: v, tag: bigfloat)
    }

    // MARK: - Tags 21, 22, 23: expected later encoding

    /// Asks a converter to JSON to write the byte strings in `content` in
    /// base64url (RFC 8949 section 3.4.5.2). The content is any item; byte
    /// strings at any depth in it are meant.
    public static func expectedBase64URL(_ content: CBORValue) -> CBORValue { .tag(expectedBase64URL, content) }
    /// Like `expectedBase64URL(_:)`, for base64.
    public static func expectedBase64(_ content: CBORValue) -> CBORValue { .tag(expectedBase64, content) }
    /// Like `expectedBase64URL(_:)`, for base16 (hexadecimal digits).
    public static func expectedBase16(_ content: CBORValue) -> CBORValue { .tag(expectedBase16, content) }

    public static func expectedBase64URL(from v: CBORValue) -> CBORValue? { content(of: v, tag: expectedBase64URL) }
    public static func expectedBase64(from v: CBORValue) -> CBORValue? { content(of: v, tag: expectedBase64) }
    public static func expectedBase16(from v: CBORValue) -> CBORValue? { content(of: v, tag: expectedBase16) }

    // MARK: - Tag 24: encoded CBOR

    /// The content is a byte string holding a valid CBOR encoding.
    ///
    /// When `v` cannot be encoded (nested too deeply, or holding a reserved
    /// simple value), the result is `.tag(24, v)` instead of an empty byte
    /// string, so encoding it fails with the same error rather than writing
    /// `24(h'')`. Use `encodedCBORChecked(_:)` to get that error here.
    public static func encodedCBOR(_ v: CBORValue) -> CBORValue {
        (try? encodedCBORChecked(v)) ?? .tag(encodedCBOR, v)
    }

    /// Like `encodedCBOR(_:)`, but throws `CBOREncodingError` when `v`
    /// cannot be encoded.
    public static func encodedCBORChecked(_ v: CBORValue) throws -> CBORValue {
        .tag(encodedCBOR, .bytes(try CBORValueEncoder().encode(v)))
    }
    public static func encodedCBOR(from v: CBORValue) -> CBORValue? {
        guard case .tag(let n, .bytes(let b)) = v, n == encodedCBOR else { return nil }
        return try? CBORValueDecoder().decodeOnly(b)
    }

    // MARK: - Tag 32: URI

    public static func uri(_ s: String) -> CBORValue { .tag(uri, .text(s)) }
    public static func uri(from v: CBORValue) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == uri else { return nil }
        return s
    }

    // MARK: - Tags 33, 34: base64url / base64

    public static func base64url(_ s: String) -> CBORValue { .tag(base64url, .text(s)) }
    public static func base64(_ s: String) -> CBORValue { .tag(base64, .text(s)) }
    public static func base64url(from v: CBORValue) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == base64url else { return nil }
        return s
    }
    public static func base64(from v: CBORValue) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == base64 else { return nil }
        return s
    }

    // MARK: - Tag 36: MIME message, with its headers

    public static func mimeMessage(_ s: String) -> CBORValue { .tag(mimeMessage, .text(s)) }
    public static func mimeMessage(from v: CBORValue) -> String? {
        guard case .tag(let n, .text(let s)) = v, n == mimeMessage else { return nil }
        return s
    }

    // MARK: - Tag 55799: self-described CBOR prefix

    public static func selfDescribed(_ v: CBORValue) -> CBORValue { .tag(selfDescribed, v) }
    public static func selfDescribed(from v: CBORValue) -> CBORValue? {
        content(of: v, tag: selfDescribed)
    }

    // MARK: - Private helpers

    private static func content(of v: CBORValue, tag: UInt64) -> CBORValue? {
        guard case .tag(let n, let content) = v, n == tag else { return nil }
        return content
    }

    /// Unwrap a tag whose content is an exponent and a mantissa, as `(mantissa, exponent)`.
    private static func pair(from v: CBORValue, tag: UInt64) -> (CBORValue, Int)? {
        guard case .tag(let n, .array(let a)) = v, n == tag, a.count == 2 else { return nil }
        guard let exponent: Int = integer(from: a[0]) else { return nil }
        switch a[1] {
        case .uint, .negint, .tag(bignumPositive, .bytes), .tag(bignumNegative, .bytes): return (a[1], exponent)
        default: return nil
        }
    }
}

extension CBORTags {
    // These took tags 21 to 23 for the types of their content. The tags say
    // how byte strings are written in JSON, whatever the content is.
    @available(*, deprecated, renamed: "expectedBase64URL")
    public static var expectedBytes: UInt64 { 21 }
    @available(*, deprecated, renamed: "expectedBase64")
    public static var expectedText: UInt64 { 22 }
    @available(*, deprecated, renamed: "expectedBase16")
    public static var expectedArray: UInt64 { 23 }

    @available(*, deprecated, message: "Use expectedBase64URL(_:), which takes any value.")
    public static func expectedBytes(_ b: [UInt8]) -> CBORValue { .tag(21, .bytes(b)) }
    @available(*, deprecated, message: "Tag 22 asks for base64. Use expectedBase64(_:), which takes any value.")
    public static func expectedText(_ s: String) -> CBORValue { .tag(22, .text(s)) }
    @available(*, deprecated, message: "Tag 23 asks for base16. Use expectedBase16(_:), which takes any value.")
    public static func expectedArray(_ a: [CBORValue]) -> CBORValue { .tag(23, .array(a)) }

    @available(*, deprecated, message: "Use expectedBase64URL(from:).")
    public static func expectedBytes(from v: CBORValue) -> [UInt8]? {
        guard case .tag(21, .bytes(let b)) = v else { return nil }
        return b
    }
    @available(*, deprecated, message: "Use expectedBase64(from:).")
    public static func expectedText(from v: CBORValue) -> String? {
        guard case .tag(22, .text(let s)) = v else { return nil }
        return s
    }
    @available(*, deprecated, message: "Use expectedBase16(from:).")
    public static func expectedArray(from v: CBORValue) -> [CBORValue]? {
        guard case .tag(23, .array(let a)) = v else { return nil }
        return a
    }
}

import Foundation

/// `Decimal` as a decimal fraction (tag 4).
enum DecimalValue {
    static func write(_ decimal: Decimal) throws -> CBORValue {
        guard !decimal.isNaN else { throw CBORCodableError(kind: .invalidDecimal, codingPath: []) }
        var digits = Array(decimal.significand.description.utf8)
        var exponent = decimal.exponent
        while exponent < 0, digits.count > 1, digits.last == UInt8(ascii: "0") {
            digits.removeLast()
            exponent += 1
        }
        if digits == [UInt8(ascii: "0")] { exponent = 0 }
        // Whole numbers of up to 64 bits have the exponent 0.
        if exponent > 0, exponent <= 19 {
            let whole = digits + Array(repeating: UInt8(ascii: "0"), count: exponent)
            if UInt64(String(decoding: whole, as: UTF8.self)) != nil { (digits, exponent) = (whole, 0) }
        }
        let isNegative = decimal < 0
        let mantissa: CBORValue
        if let small = UInt64(String(decoding: digits, as: UTF8.self)) {
            mantissa = isNegative ? .negint(small - 1) : .uint(small)
        } else {
            let bytes = Magnitude.bytes(ofDigits: digits)
            mantissa = isNegative ? CBORTags.bignumNegative(Magnitude.adding(-1, to: bytes)) : CBORTags.bignumPositive(bytes)
        }
        return CBORTags.decimalFraction(mantissa, exponent)
    }

    /// The exact value of a decimal fraction or an integer, bignums included,
    /// or an error if `Decimal` cannot hold it exactly.
    static func read(_ value: CBORValue) throws -> Decimal {
        let error = CBORCodableError(kind: .invalidDecimal, codingPath: [])
        var (number, exponent) = (value, 0)
        if case .tag(CBORTags.decimalFraction, _) = value {
            guard let parts = CBORTags.decimalFraction(from: value) else { throw error }
            (number, exponent) = (parts.numerator, parts.exponent)
        }
        let isNegative: Bool
        var bytes: [UInt8]
        switch number {
        case .uint(let n): (isNegative, bytes) = (false, withUnsafeBytes(of: n.bigEndian, Array.init))
        case .negint(let n): (isNegative, bytes) = (true, withUnsafeBytes(of: n.bigEndian, Array.init))
        case .tag(CBORTags.bignumPositive, .bytes(let n)): (isNegative, bytes) = (false, n)
        case .tag(CBORTags.bignumNegative, .bytes(let n)): (isNegative, bytes) = (true, n)
        default: throw error
        }
        bytes = Array(bytes.drop { $0 == 0 })
        guard bytes.count <= 16 else { throw error }
        if isNegative { bytes = Magnitude.adding(1, to: bytes) }
        var digits = Magnitude.digits(of: bytes)
        guard digits != "0" else { return 0 }
        let posix = Locale(identifier: "en_US_POSIX")
        // Move zeros between the digits and the exponent until it fits.
        while exponent < -128, digits.hasSuffix("0") {
            digits.removeLast()
            exponent += 1
        }
        while exponent > 127, digits.utf8.count < 39 {
            digits.append("0")
            exponent -= 1
        }
        guard (-128...127).contains(exponent),
              // Digits that do not fit are rounded, which shows here.
              let significand = Decimal(string: digits, locale: posix), significand.description == digits,
              let result = Decimal(string: "\(isNegative ? "-" : "")\(digits)e\(exponent)", locale: posix),
              !result.isNaN else { throw error }
        return result
    }
}

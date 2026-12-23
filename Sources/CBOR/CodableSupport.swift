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
        /// No longer used: a significand of more than 64 bits is written as a
        /// bignum.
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

/// A value under construction while encoding. Exactly one of `scalar`, `map`,
/// and `array` is set once encoding completes.
final class Node {
    var scalar: CBORValue?
    var map: [(key: CBORValue, value: Node)]?
    var array: [Node]?

    init() {}
    init(scalar: CBORValue) { self.scalar = scalar }

    /// The finished `CBORValue` of this node and all below it.
    func resolve() -> CBORValue {
        if let scalar { return scalar }
        if let map {
            // A key encoded twice counts once, with its last value.
            var entries: [(key: CBORValue, value: CBORValue)] = []
            entries.reserveCapacity(map.count)
            var positions: [CBORValue: Int] = [:]
            positions.reserveCapacity(map.count)
            for (key, node) in map {
                if let position = positions.updateValue(entries.count, forKey: key) {
                    positions[key] = position
                    entries[position].value = node.resolve()
                } else {
                    entries.append((key, node.resolve()))
                }
            }
            return .map(entries)
        }
        if let array { return .array(array.map { $0.resolve() }) }
        // A value that encoded nothing.
        return .null
    }
}

/// The key of a super class that is encoded without a key of its own.
struct SuperKey: CodingKey {
    var stringValue: String { "super" }
    var intValue: Int? { nil }
    init() {}
    init?(stringValue: String) { nil }
    init?(intValue: Int) { nil }
}

/// A `CodingKey` for array indices.
struct IndexKey: CodingKey {
    let index: Int
    var stringValue: String { String(index) }
    var intValue: Int? { index }
    init(_ index: Int) { self.index = index }
    init?(stringValue: String) { nil }
    init?(intValue: Int) { index = intValue }
}

extension CodingKey {
    /// Whether this key is a number written in text, as the integer keys of a
    /// dictionary are, and not a name with a number of its own.
    var isNumeral: Bool { intValue.map { String($0) == stringValue } ?? false }

    /// The key of a map entry for this key.
    func value(byInteger: Bool) -> CBORValue {
        // The key "007" of a dictionary has the `intValue` 7, but is not 7.
        guard byInteger, let intValue, isNumeral || Int(stringValue) == nil else { return .text(stringValue) }
        return integerValue(intValue)
    }
}

// MARK: - Numbers

func integerValue<T: BinaryInteger>(_ value: T) -> CBORValue {
    // The argument of a negative integer is -1 - n, which is ~n.
    value < 0 ? .negint(UInt64(truncatingIfNeeded: ~value)) : .uint(UInt64(truncatingIfNeeded: value))
}

/// A CBOR value as an integer, if it is one and fits.
func integer<T: FixedWidthInteger>(from value: CBORValue) -> T? {
    switch value {
    case .uint(let n): return T(exactly: n)
    case .negint(let n):
        guard T.isSigned, let positive = T(exactly: n) else { return nil }
        return ~positive
    default: return nil
    }
}

/// A CBOR number (integer or float) as a `Double`, or nil if not a number.
func numberAsDouble(_ v: CBORValue) -> Double? {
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

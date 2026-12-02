import Foundation

/// Errors from encoding CBOR.
public struct CBOREncodingError: Error, CustomStringConvertible {
    public enum Kind: Equatable {
        case unsupportedValue
    }

    public let kind: Kind

    public var description: String {
        "CBOR encoding error \(kind)"
    }
}

/// Encodes CBOR values to bytes.
///
/// `preferred` (the default) produces the preferred serialization of
/// RFC 8949 section 4.2: shortest integer and length forms, and the
/// shortest float that keeps the value. `deterministic` additionally
/// sorts map keys by their encoded bytes, as section 4.2.1 requires.
public struct Encoder: Sendable {
    public enum Mode: Sendable {
        /// Preferred serialization (shortest forms).
        case preferred
        /// Deterministic encoding (RFC 8949 section 4.2.1).
        case deterministic
    }

    public var mode: Mode

    public init(mode: Mode = .preferred) {
        self.mode = mode
    }

    /// Encode `value` to its CBOR byte form.
    public func encode(_ value: Value) throws -> [UInt8] {
        // M3: encoding arrives then.
        _ = value
        throw CBOREncodingError(kind: .unsupportedValue)
    }
}

import Foundation

/// Errors from decoding CBOR. Every case carries the byte offset where the
/// problem was found.
public struct CBORDecodingError: Error, CustomStringConvertible {
    public enum Kind: Equatable {
        case truncated
        case reservedAdditionalInfo
        case breakOutsideIndefinite
        case invalidUTF8
        case lengthPastEnd
        case depthLimitExceeded
        case sizeLimitExceeded
    }

    public let kind: Kind
    public let offset: Int

    public var description: String {
        "CBOR decoding error \(kind) at byte offset \(offset)"
    }
}

/// Decodes CBOR from bytes.
///
/// The decoder never trusts a declared length: every length is checked
/// against the bytes that remain before anything is allocated. Nesting
/// depth and total size are bounded by `limits`.
public struct Decoder: Sendable {
    /// Limits on the decoded data.
    public struct Limits: Sendable {
        /// Maximum nesting depth of arrays and maps.
        public var maxDepth: Int
        /// Maximum total size in bytes of the input.
        public var maxInputBytes: Int

        public init(maxDepth: Int = 100, maxInputBytes: Int = 1 << 30) {
            self.maxDepth = maxDepth
            self.maxInputBytes = maxInputBytes
        }
    }

    public var limits: Limits

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    /// Decode a single CBOR item from `bytes`.
    ///
    /// - Returns: the decoded value and the offset just past the item.
    /// - Throws: `CBORDecodingError` with the failing byte offset.
    public func decode(_ bytes: [UInt8]) throws -> (value: Value, end: Int) {
        // M1: data model only. Decoding arrives in M2.
        _ = bytes
        throw CBORDecodingError(kind: .truncated, offset: 0)
    }

    /// Decode a single CBOR item from `data`.
    public func decode(_ data: Data) throws -> (value: Value, end: Int) {
        try decode(Array(data))
    }
}

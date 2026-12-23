import Foundation

/// Encodes Swift `Codable` values into CBOR.
///
/// `CBOREncoder` maps Swift types onto CBOR data items:
/// - structs and enums with associated values become maps (or, for simple
///   enums, a single value);
/// - arrays become CBOR arrays;
/// - dictionaries with `String` or `Int` keys become CBOR maps;
/// - `Data` becomes a byte string;
/// - `Date` uses the configured strategy, and `Decimal` becomes a decimal
///   fraction (tag 4);
/// - nested containers are supported to any depth.
///
/// Map keys are written either by their `CodingKeys` name (the default) or by
/// their integer raw value, for COSE/CWT-style payloads.
public final class CBOREncoder: Encoder {

    /// How a `Date` is encoded.
    public enum DateEncodingStrategy: Sendable {
        /// Tag 0 with an RFC 3339 text string.
        case tag0
        /// Tag 1 with epoch seconds as a float.
        case tag1
        /// A plain number: seconds since the reference date (2001-01-01).
        case plain
    }

    /// How map keys are written.
    public enum KeyStrategy: Sendable {
        /// Keys are the `CodingKeys` names (text).
        case byName
        /// Keys are the `CodingKeys` integer raw values (COSE/CWT style).
        case byIntegerCodingKeys
    }

    /// The root node this encoder writes into.
    let node: Node
    let dateStrategy: DateEncodingStrategy
    let keyStrategy: KeyStrategy
    /// How the finished item is written. With `.deterministic`, equal values
    /// give equal bytes, also for dictionaries, whose order is otherwise a
    /// different one in every run of a program.
    public let mode: CBORValueEncoder.Mode
    public var codingPath: [CodingKey]
    public var userInfo: [CodingUserInfoKey: Any]

    /// Create an encoder with the given strategies.
    public init(dateEncodingStrategy: DateEncodingStrategy = .tag0,
                keyStrategy: KeyStrategy = .byName,
                mode: CBORValueEncoder.Mode = .preferred) {
        self.node = Node()
        self.mode = mode
        self.dateStrategy = dateEncodingStrategy
        self.keyStrategy = keyStrategy
        self.codingPath = []
        self.userInfo = [:]
    }

    /// An encoder for a value inside the one that `parent` encodes.
    private init(parent: CBOREncoder, node: Node, codingPath: [CodingKey]) {
        self.node = node
        self.dateStrategy = parent.dateStrategy
        self.keyStrategy = parent.keyStrategy
        self.mode = parent.mode
        self.codingPath = codingPath
        self.userInfo = parent.userInfo
    }

    // MARK: - Public API

    /// Encode a `Codable` value into CBOR bytes.
    public func encode<T: Encodable>(_ value: T) throws -> Data {
        Data(try encodeBytes(value))
    }

    /// Encode a `Codable` value into a CBOR byte array.
    public func encodeBytes<T: Encodable>(_ value: T) throws -> [UInt8] {
        let node = Node()
        try encodeLeaf(value, into: node, codingPath: [])
        return try CBORValueEncoder(mode: mode).encode(node.resolve())
    }

    // MARK: - Encoder protocol

    public func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        node.map = node.map ?? []
        return KeyedEncodingContainer(KeyedEncodingContainerImpl<Key>(encoder: self))
    }

    public func unkeyedContainer() -> UnkeyedEncodingContainer {
        node.array = node.array ?? []
        return UnkeyedEncodingContainerImpl(encoder: self)
    }

    public func singleValueContainer() -> SingleValueEncodingContainer {
        return SingleValueEncodingContainerImpl(encoder: self)
    }

    // MARK: - Internals

    /// An encoder that writes into `node`.
    func makeChild(node: Node, codingPath: [CodingKey]) -> CBOREncoder {
        CBOREncoder(parent: self, node: node, codingPath: codingPath)
    }

    /// Encode a value into `node`, intercepting `Date`, `Data`, and `Decimal`,
    /// whose own encoding is made for JSON.
    func encodeLeaf<T: Encodable>(_ value: T, into node: Node, codingPath: [CodingKey]) throws {
        switch value {
        case let date as Date:
            node.scalar = try dateAsValue(date, codingPath: codingPath)
        case let data as Data:
            node.scalar = .bytes(Array(data))
        case let decimal as Decimal:
            do {
                node.scalar = try DecimalValue.write(decimal)
            } catch let error as CBORCodableError {
                throw CBORCodableError(kind: error.kind, codingPath: codingPath.map(\.stringValue))
            }
        default:
            let child = makeChild(node: Node(), codingPath: codingPath)
            try value.encode(to: child)
            node.scalar = child.node.resolve()
        }
    }

    private func dateAsValue(_ date: Date, codingPath: [CodingKey]) throws -> CBORValue {
        switch dateStrategy {
        case .tag0:
            guard let text = DateText.write(date) else {
                throw CBORCodableError(kind: .invalidDate, codingPath: codingPath.map(\.stringValue))
            }
            return .tag(CBORTags.dateTime, .text(text))
        case .tag1:
            return .tag(CBORTags.epoch, .double(date.timeIntervalSince1970))
        case .plain:
            return .double(date.timeIntervalSinceReferenceDate)
        }
    }
}

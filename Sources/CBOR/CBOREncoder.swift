import Foundation

/// Encodes Swift `Codable` values into CBOR.
///
/// `CBOREncoder` maps Swift types onto CBOR data items:
/// - structs and enums with associated values become maps (or, for simple
///   enums, a single value);
/// - arrays become CBOR arrays;
/// - dictionaries with `String` or `Int` keys become CBOR maps;
/// - `Data` becomes a byte string;
/// - `Date` and `Decimal` use the configured strategies;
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
    public var codingPath: [CodingKey]
    public var userInfo: [CodingUserInfoKey: Any]

    /// Create an encoder with the given strategies.
    public init(dateEncodingStrategy: DateEncodingStrategy = .tag0,
                keyStrategy: KeyStrategy = .byName) {
        self.node = Node()
        self.dateStrategy = dateEncodingStrategy
        self.keyStrategy = keyStrategy
        self.codingPath = []
        self.userInfo = [:]
    }

    private init(node: Node,
                 dateStrategy: DateEncodingStrategy,
                 keyStrategy: KeyStrategy,
                 codingPath: [CodingKey],
                 userInfo: [CodingUserInfoKey: Any]) {
        self.node = node
        self.dateStrategy = dateStrategy
        self.keyStrategy = keyStrategy
        self.codingPath = codingPath
        self.userInfo = userInfo
    }

    // MARK: - Public API

    /// Encode a `Codable` value into CBOR bytes.
    public func encode<T: Encodable>(_ value: T) throws -> Data {
        Data(try encodeBytes(value))
    }

    /// Encode a `Codable` value into a CBOR byte array.
    public func encodeBytes<T: Encodable>(_ value: T) throws -> [UInt8] {
        let v = try encodeValue(value)
        return try CBORValueEncoder().encode(v)
    }

    // MARK: - Encoder protocol

    public func container<Key: CodingKey>(keyedBy type: Key.Type) -> KeyedEncodingContainer<Key> {
        node.map = node.map ?? []
        return KeyedEncodingContainer(KeyedEncodingContainerImpl<Key>(encoder: self, node: node))
    }

    public func unkeyedContainer() -> UnkeyedEncodingContainer {
        node.array = node.array ?? []
        return UnkeyedEncodingContainerImpl(encoder: self, node: node)
    }

    public func singleValueContainer() -> SingleValueEncodingContainer {
        return SingleValueEncodingContainerImpl(encoder: self, node: node)
    }

    // MARK: - Internals

    /// Build the `Value` tree for `value` and return it.
    private func encodeValue<T: Encodable>(_ value: T) throws -> Value {
        let node = Node()
        let child = CBOREncoder(node: node,
                                dateStrategy: dateStrategy,
                                keyStrategy: keyStrategy,
                                codingPath: [],
                                userInfo: userInfo)
        try value.encode(to: child)
        return try child.node.resolve()
    }

    /// Create a child encoder bound to a fresh node, for encoding a nested value.
    func makeChild(codingPath: [CodingKey]) -> CBOREncoder {
        CBOREncoder(node: Node(),
                    dateStrategy: dateStrategy,
                    keyStrategy: keyStrategy,
                    codingPath: codingPath,
                    userInfo: userInfo)
    }

    /// Encode a leaf value into `node`, intercepting `Date`, `Data` and
    /// `Decimal` so they use the configured strategies. Anything else is
    /// delegated to a child encoder.
    func encodeLeaf<T: Encodable>(_ value: T, into node: Node, codingPath: [CodingKey]) throws {
        if let date = value as? Date {
            node.scalar = dateAsValue(date)
        } else if let data = value as? Data {
            node.scalar = .bytes(Array(data))
        } else if let dec = value as? Decimal {
            node.scalar = try decimalAsValue(dec)
        } else {
            let child = makeChild(codingPath: codingPath)
            try value.encode(to: child)
            node.scalar = try child.node.resolve()
        }
    }

    private func dateAsValue(_ date: Date) -> Value {
        switch dateStrategy {
        case .tag0:
            return .tag(Tags.dateTime, .text(iso8601String(from: date)))
        case .tag1:
            return .tag(Tags.epoch, .double(date.timeIntervalSince1970))
        case .plain:
            return .double(date.timeIntervalSinceReferenceDate)
        }
    }
}

// MARK: - Containers

private final class SingleValueEncodingContainerImpl: SingleValueEncodingContainer {
    let encoder: CBOREncoder
    let node: Node

    var codingPath: [CodingKey] { encoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { encoder.userInfo }

    init(encoder: CBOREncoder, node: Node) {
        self.encoder = encoder
        self.node = node
    }

    func encodeNil() throws { node.scalar = .null }
    func encode(_ value: Bool) throws { node.scalar = value ? .trueValue : .falseValue }
    func encode(_ value: String) throws { node.scalar = .text(value) }
    func encode(_ value: Double) throws { node.scalar = .double(value) }
    func encode(_ value: Float) throws { node.scalar = .double(Double(value)) }
    func encode(_ value: Int) throws { node.scalar = intAsValue(value) }
    func encode(_ value: Int8) throws { node.scalar = intAsValue(Int(value)) }
    func encode(_ value: Int16) throws { node.scalar = intAsValue(Int(value)) }
    func encode(_ value: Int32) throws { node.scalar = intAsValue(Int(value)) }
    func encode(_ value: Int64) throws { node.scalar = intAsValue(Int(value)) }
    func encode(_ value: UInt) throws { node.scalar = .uint(UInt64(value)) }
    func encode(_ value: UInt8) throws { node.scalar = .uint(UInt64(value)) }
    func encode(_ value: UInt16) throws { node.scalar = .uint(UInt64(value)) }
    func encode(_ value: UInt32) throws { node.scalar = .uint(UInt64(value)) }
    func encode(_ value: UInt64) throws { node.scalar = .uint(value) }

    func encode<T: Encodable>(_ value: T) throws {
        try encoder.encodeLeaf(value, into: node, codingPath: codingPath)
    }
}

private final class KeyedEncodingContainerImpl<K: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: CBOREncoder
    let node: Node

    var codingPath: [CodingKey] { encoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { encoder.userInfo }

    init(encoder: CBOREncoder, node: Node) {
        self.encoder = encoder
        self.node = node
    }

    private func keyAsValue(_ key: K) -> Value {
        switch encoder.keyStrategy {
        case .byName:
            return .text(key.stringValue)
        case .byIntegerCodingKeys:
            if let iv = key.intValue { return intAsValue(iv) }
            return .text(key.stringValue)
        }
    }

    private func append(_ key: K, _ value: Value) {
        node.map!.append((keyAsValue(key), Node(scalar: value)))
    }

    private func appendChild(_ key: K, _ child: CBOREncoder) {
        node.map!.append((keyAsValue(key), child.node))
    }

    func encodeNil(forKey key: K) throws { append(key, .null) }
    func encode(_ value: Bool, forKey key: K) throws { append(key, value ? .trueValue : .falseValue) }
    func encode(_ value: String, forKey key: K) throws { append(key, .text(value)) }
    func encode(_ value: Double, forKey key: K) throws { append(key, .double(value)) }
    func encode(_ value: Float, forKey key: K) throws { append(key, .double(Double(value))) }
    func encode(_ value: Int, forKey key: K) throws { append(key, intAsValue(value)) }
    func encode(_ value: Int8, forKey key: K) throws { append(key, intAsValue(Int(value))) }
    func encode(_ value: Int16, forKey key: K) throws { append(key, intAsValue(Int(value))) }
    func encode(_ value: Int32, forKey key: K) throws { append(key, intAsValue(Int(value))) }
    func encode(_ value: Int64, forKey key: K) throws { append(key, intAsValue(Int(value))) }
    func encode(_ value: UInt, forKey key: K) throws { append(key, .uint(UInt64(value))) }
    func encode(_ value: UInt8, forKey key: K) throws { append(key, .uint(UInt64(value))) }
    func encode(_ value: UInt16, forKey key: K) throws { append(key, .uint(UInt64(value))) }
    func encode(_ value: UInt32, forKey key: K) throws { append(key, .uint(UInt64(value))) }
    func encode(_ value: UInt64, forKey key: K) throws { append(key, .uint(value)) }

    func encode<T: Encodable>(_ value: T, forKey key: K) throws {
        let n = Node()
        node.map!.append((keyAsValue(key), n))
        try encoder.encodeLeaf(value, into: n, codingPath: codingPath + [key])
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: K) -> KeyedEncodingContainer<NestedKey> {
        let child = encoder.makeChild(codingPath: codingPath + [key])
        node.map!.append((keyAsValue(key), child.node))
        child.node.map = []
        return KeyedEncodingContainer(KeyedEncodingContainerImpl<NestedKey>(encoder: encoder, node: child.node))
    }

    func nestedUnkeyedContainer(forKey key: K) -> UnkeyedEncodingContainer {
        let child = encoder.makeChild(codingPath: codingPath + [key])
        node.map!.append((keyAsValue(key), child.node))
        child.node.array = []
        return UnkeyedEncodingContainerImpl(encoder: encoder, node: child.node)
    }

    func superEncoder() -> Encoder {
        let child = encoder.makeChild(codingPath: codingPath)
        // Append under an empty key; superEncoder without a key is a corner case.
        node.map!.append((.text(""), child.node))
        return child
    }

    func superEncoder(forKey key: K) -> Encoder {
        let child = encoder.makeChild(codingPath: codingPath + [key])
        node.map!.append((keyAsValue(key), child.node))
        return child
    }
}

private final class UnkeyedEncodingContainerImpl: UnkeyedEncodingContainer {
    let encoder: CBOREncoder
    let node: Node

    var codingPath: [CodingKey] { encoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { encoder.userInfo }
    var count: Int { node.array!.count }

    init(encoder: CBOREncoder, node: Node) {
        self.encoder = encoder
        self.node = node
    }

    private func append(_ value: Value) {
        node.array!.append(Node(scalar: value))
    }

    private func appendChild(_ child: CBOREncoder) {
        node.array!.append(child.node)
    }

    func encodeNil() throws { append(.null) }
    func encode(_ value: Bool) throws { append(value ? .trueValue : .falseValue) }
    func encode(_ value: String) throws { append(.text(value)) }
    func encode(_ value: Double) throws { append(.double(value)) }
    func encode(_ value: Float) throws { append(.double(Double(value))) }
    func encode(_ value: Int) throws { append(intAsValue(value)) }
    func encode(_ value: Int8) throws { append(intAsValue(Int(value))) }
    func encode(_ value: Int16) throws { append(intAsValue(Int(value))) }
    func encode(_ value: Int32) throws { append(intAsValue(Int(value))) }
    func encode(_ value: Int64) throws { append(intAsValue(Int(value))) }
    func encode(_ value: UInt) throws { append(.uint(UInt64(value))) }
    func encode(_ value: UInt8) throws { append(.uint(UInt64(value))) }
    func encode(_ value: UInt16) throws { append(.uint(UInt64(value))) }
    func encode(_ value: UInt32) throws { append(.uint(UInt64(value))) }
    func encode(_ value: UInt64) throws { append(.uint(value)) }

    func encode<T: Encodable>(_ value: T) throws {
        let n = Node()
        node.array!.append(n)
        try encoder.encodeLeaf(value, into: n, codingPath: codingPath + [_IntKey(index: count)])
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        let child = encoder.makeChild(codingPath: codingPath)
        node.array!.append(child.node)
        child.node.map = []
        return KeyedEncodingContainer(KeyedEncodingContainerImpl<NestedKey>(encoder: encoder, node: child.node))
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer {
        let child = encoder.makeChild(codingPath: codingPath)
        node.array!.append(child.node)
        child.node.array = []
        return UnkeyedEncodingContainerImpl(encoder: encoder, node: child.node)
    }

    func superEncoder() -> Encoder {
        let child = encoder.makeChild(codingPath: codingPath)
        node.array!.append(child.node)
        return child
    }
}

import Foundation

struct SingleValueEncodingContainerImpl: SingleValueEncodingContainer {
    let encoder: CBOREncoder
    var codingPath: [CodingKey] { encoder.codingPath }

    func encodeNil() throws { encoder.node.scalar = .null }
    func encode(_ value: Bool) throws { encoder.node.scalar = value ? .trueValue : .falseValue }
    func encode(_ value: String) throws { encoder.node.scalar = .text(value) }
    func encode(_ value: Double) throws { encoder.node.scalar = .double(value) }
    func encode(_ value: Float) throws { encoder.node.scalar = .single(value) }
    func encode(_ value: Int) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: Int8) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: Int16) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: Int32) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: Int64) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: UInt) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: UInt8) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: UInt16) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: UInt32) throws { encoder.node.scalar = integerValue(value) }
    func encode(_ value: UInt64) throws { encoder.node.scalar = integerValue(value) }

    func encode<T: Encodable>(_ value: T) throws {
        try encoder.encodeLeaf(value, into: encoder.node, codingPath: codingPath)
    }
}

/// Appends to the map of its encoder's node.
struct KeyedEncodingContainerImpl<K: CodingKey>: KeyedEncodingContainerProtocol {
    let encoder: CBOREncoder
    var codingPath: [CodingKey] { encoder.codingPath }

    private func append(_ value: CBORValue, _ key: K) {
        append(Node(scalar: value), key)
    }

    private func append(_ node: Node, _ key: some CodingKey) {
        encoder.node.map!.append((key.value(byInteger: encoder.keyStrategy == .byIntegerCodingKeys), node))
    }

    private func child(_ key: some CodingKey) -> CBOREncoder {
        let child = encoder.makeChild(node: Node(), codingPath: codingPath + [key])
        append(child.node, key)
        return child
    }

    func encodeNil(forKey key: K) throws { append(.null, key) }
    func encode(_ value: Bool, forKey key: K) throws { append(value ? .trueValue : .falseValue, key) }
    func encode(_ value: String, forKey key: K) throws { append(.text(value), key) }
    func encode(_ value: Double, forKey key: K) throws { append(.double(value), key) }
    func encode(_ value: Float, forKey key: K) throws { append(.single(value), key) }
    func encode(_ value: Int, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: Int8, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: Int16, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: Int32, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: Int64, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: UInt, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: UInt8, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: UInt16, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: UInt32, forKey key: K) throws { append(integerValue(value), key) }
    func encode(_ value: UInt64, forKey key: K) throws { append(integerValue(value), key) }

    func encode<T: Encodable>(_ value: T, forKey key: K) throws {
        let node = Node()
        append(node, key)
        try encoder.encodeLeaf(value, into: node, codingPath: codingPath + [key])
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: K) -> KeyedEncodingContainer<NestedKey> {
        child(key).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: K) -> UnkeyedEncodingContainer { child(key).unkeyedContainer() }
    func superEncoder() -> Encoder { child(SuperKey()) }
    func superEncoder(forKey key: K) -> Encoder { child(key) }
}

/// Appends to the array of its encoder's node.
struct UnkeyedEncodingContainerImpl: UnkeyedEncodingContainer {
    let encoder: CBOREncoder
    var codingPath: [CodingKey] { encoder.codingPath }
    var count: Int { encoder.node.array!.count }

    private func append(_ value: CBORValue) {
        encoder.node.array!.append(Node(scalar: value))
    }

    private func child() -> CBOREncoder {
        let child = encoder.makeChild(node: Node(), codingPath: codingPath + [IndexKey(count)])
        encoder.node.array!.append(child.node)
        return child
    }

    func encodeNil() throws { append(.null) }
    func encode(_ value: Bool) throws { append(value ? .trueValue : .falseValue) }
    func encode(_ value: String) throws { append(.text(value)) }
    func encode(_ value: Double) throws { append(.double(value)) }
    func encode(_ value: Float) throws { append(.single(value)) }
    func encode(_ value: Int) throws { append(integerValue(value)) }
    func encode(_ value: Int8) throws { append(integerValue(value)) }
    func encode(_ value: Int16) throws { append(integerValue(value)) }
    func encode(_ value: Int32) throws { append(integerValue(value)) }
    func encode(_ value: Int64) throws { append(integerValue(value)) }
    func encode(_ value: UInt) throws { append(integerValue(value)) }
    func encode(_ value: UInt8) throws { append(integerValue(value)) }
    func encode(_ value: UInt16) throws { append(integerValue(value)) }
    func encode(_ value: UInt32) throws { append(integerValue(value)) }
    func encode(_ value: UInt64) throws { append(integerValue(value)) }

    func encode<T: Encodable>(_ value: T) throws {
        let node = Node()
        let path = codingPath + [IndexKey(count)]
        encoder.node.array!.append(node)
        try encoder.encodeLeaf(value, into: node, codingPath: path)
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) -> KeyedEncodingContainer<NestedKey> {
        child().container(keyedBy: type)
    }

    func nestedUnkeyedContainer() -> UnkeyedEncodingContainer { child().unkeyedContainer() }
    func superEncoder() -> Encoder { child() }
}

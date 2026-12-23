import Foundation

struct SingleValueDecodingContainerImpl: SingleValueDecodingContainer {
    let decoder: CBORDecoder
    var codingPath: [CodingKey] { decoder.codingPath }

    func decodeNil() -> Bool { CBORDecoder.isNil(decoder.value) }
    func decode(_ type: Bool.Type) throws -> Bool { try decoder.bool(decoder.value, nil) }
    func decode(_ type: String.Type) throws -> String { try decoder.string(decoder.value, nil) }
    func decode(_ type: Double.Type) throws -> Double { try decoder.double(decoder.value, nil) }
    func decode(_ type: Float.Type) throws -> Float { try decoder.float(decoder.value, nil) }
    func decode(_ type: Int.Type) throws -> Int { try decoder.integer(decoder.value, nil) }
    func decode(_ type: Int8.Type) throws -> Int8 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: Int16.Type) throws -> Int16 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: Int32.Type) throws -> Int32 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: Int64.Type) throws -> Int64 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: UInt.Type) throws -> UInt { try decoder.integer(decoder.value, nil) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try decoder.integer(decoder.value, nil) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try decoder.integer(decoder.value, nil) }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { try decoder.decode(type, decoder.value, nil) }
}

struct KeyedDecodingContainerImpl<K: CodingKey>: KeyedDecodingContainerProtocol {
    let decoder: CBORDecoder
    private let entries: [(key: CBORValue, value: CBORValue)]
    /// The entries by key, so that decoding a map takes linear time. The
    /// first of two entries with equal keys counts.
    private let index: [CBORValue: CBORValue]

    var codingPath: [CodingKey] { decoder.codingPath }

    init(decoder: CBORDecoder, entries: [(key: CBORValue, value: CBORValue)]) {
        self.decoder = decoder
        self.entries = entries
        index = Dictionary(entries.lazy.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private func entry(_ key: some CodingKey) -> CBORValue? {
        let byInteger = decoder.keyStrategy == .byIntegerCodingKeys
        if let value = index[key.value(byInteger: byInteger)] { return value }
        // The integer keys of a dictionary may be integers or text in the data.
        return key.isNumeral ? index[key.value(byInteger: !byInteger)] : nil
    }

    private func value(_ key: some CodingKey) throws -> CBORValue {
        guard let value = entry(key) else { throw decoder.error(.valueNotFound, key) }
        return value
    }

    var allKeys: [K] {
        entries.compactMap { entry in
            if case .text(let name) = entry.key { return K(stringValue: name) }
            // Integers that `Int` cannot hold are left out.
            return integer(from: entry.key).flatMap { K(intValue: $0) }
        }
    }

    func contains(_ key: K) -> Bool { entry(key) != nil }
    func decodeNil(forKey key: K) -> Bool { entry(key).map(CBORDecoder.isNil) ?? true }
    func decode(_ type: Bool.Type, forKey key: K) throws -> Bool { try decoder.bool(value(key), key) }
    func decode(_ type: String.Type, forKey key: K) throws -> String { try decoder.string(value(key), key) }
    func decode(_ type: Double.Type, forKey key: K) throws -> Double { try decoder.double(value(key), key) }
    func decode(_ type: Float.Type, forKey key: K) throws -> Float { try decoder.float(value(key), key) }
    func decode(_ type: Int.Type, forKey key: K) throws -> Int { try decoder.integer(value(key), key) }
    func decode(_ type: Int8.Type, forKey key: K) throws -> Int8 { try decoder.integer(value(key), key) }
    func decode(_ type: Int16.Type, forKey key: K) throws -> Int16 { try decoder.integer(value(key), key) }
    func decode(_ type: Int32.Type, forKey key: K) throws -> Int32 { try decoder.integer(value(key), key) }
    func decode(_ type: Int64.Type, forKey key: K) throws -> Int64 { try decoder.integer(value(key), key) }
    func decode(_ type: UInt.Type, forKey key: K) throws -> UInt { try decoder.integer(value(key), key) }
    func decode(_ type: UInt8.Type, forKey key: K) throws -> UInt8 { try decoder.integer(value(key), key) }
    func decode(_ type: UInt16.Type, forKey key: K) throws -> UInt16 { try decoder.integer(value(key), key) }
    func decode(_ type: UInt32.Type, forKey key: K) throws -> UInt32 { try decoder.integer(value(key), key) }
    func decode(_ type: UInt64.Type, forKey key: K) throws -> UInt64 { try decoder.integer(value(key), key) }
    func decode<T: Decodable>(_ type: T.Type, forKey key: K) throws -> T { try decoder.decode(type, value(key), key) }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: K) throws -> KeyedDecodingContainer<NestedKey> {
        try decoder.child(value(key), key).container(keyedBy: type)
    }

    func nestedUnkeyedContainer(forKey key: K) throws -> UnkeyedDecodingContainer {
        try decoder.child(value(key), key).unkeyedContainer()
    }

    func superDecoder() throws -> Decoder { try decoder.child(value(SuperKey()), SuperKey()) }
    func superDecoder(forKey key: K) throws -> Decoder { try decoder.child(value(key), key) }
}

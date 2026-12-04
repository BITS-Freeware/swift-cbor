import Foundation

struct KeyedDecodingContainerImpl<K: CodingKey>: KeyedDecodingContainerProtocol {
    let decoder: CBORDecoder
    let entries: [(key: Value, value: Value)]
    /// Key lookup, built once per container so that decoding a map with n
    /// entries is O(n) instead of O(n^2). The first entry wins for a
    /// duplicate key, as before.
    private let index: [Value: Value]

    var codingPath: [CodingKey] { decoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { decoder.userInfo }

    init(decoder: CBORDecoder, entries: [(key: Value, value: Value)]) {
        self.decoder = decoder
        self.entries = entries
        var index: [Value: Value] = [:]
        index.reserveCapacity(entries.count)
        for e in entries where index[e.key] == nil {
            index[e.key] = e.value
        }
        self.index = index
    }

    private func keyAsValue(_ key: K) -> Value {
        switch decoder.keyStrategy {
        case .byName:
            return .text(key.stringValue)
        case .byIntegerCodingKeys:
            if let iv = key.intValue { return intAsValue(iv) }
            return .text(key.stringValue)
        }
    }

    private func entryValue(forKey key: K) -> Value? {
        index[keyAsValue(key)]
    }

    private func requireValue(forKey key: K) throws -> Value {
        guard let v = entryValue(forKey: key) else {
            throw CBORCodableError(kind: .valueNotFound, codingPath: decoder.pathStrings + [key.stringValue])
        }
        return v
    }

    var allKeys: [K] {
        entries.compactMap { entry in
            switch entry.key {
            case .text(let s):
                return K(stringValue: s)
            case .uint(let u):
                guard let iv = Int(exactly: u) else { return nil }
                return K(intValue: iv)
            case .negint(let n):
                // value = -(n + 1); it must fit in Int (n + 1 <= 2^63).
                guard n < UInt64(Int.max) else {
                    return n == UInt64(Int.max) ? K(intValue: Int.min) : nil
                }
                return K(intValue: -Int(n + 1))
            default:
                return nil
            }
        }
    }

    func contains(_ key: K) -> Bool { entryValue(forKey: key) != nil }

    func decodeNil(forKey key: K) -> Bool {
        guard let v = entryValue(forKey: key) else { return true }
        if case .null = v { return true }
        return false
    }

    func decode(_ type: Bool.Type, forKey key: K) throws -> Bool {
        let v = try requireValue(forKey: key)
        switch v {
        case .trueValue: return true
        case .falseValue: return false
        default: throw decoder.typeMismatch(Bool.self, found: v)
        }
    }

    func decode(_ type: String.Type, forKey key: K) throws -> String {
        let v = try requireValue(forKey: key)
        if case .text(let s) = v { return s }
        throw decoder.typeMismatch(String.self, found: v)
    }

    func decode(_ type: Double.Type, forKey key: K) throws -> Double {
        let v = try requireValue(forKey: key)
        guard let d = numberAsDouble(v) else { throw decoder.typeMismatch(Double.self, found: v) }
        return d
    }

    func decode(_ type: Float.Type, forKey key: K) throws -> Float {
        let v = try requireValue(forKey: key)
        guard let d = numberAsDouble(v) else { throw decoder.typeMismatch(Float.self, found: v) }
        return Float(d)
    }

    func decode(_ type: Int.Type, forKey key: K) throws -> Int {
        let v = try requireValue(forKey: key)
        guard let i = valueAsInt(v) else { throw decoder.typeMismatch(Int.self, found: v) }
        return i
    }

    func decode(_ type: Int8.Type, forKey key: K) throws -> Int8 {
        let v = try requireValue(forKey: key)
        guard let i = valueAsInt(v), let r = Int8(exactly: i) else { throw decoder.typeMismatch(Int8.self, found: v) }
        return r
    }

    func decode(_ type: Int16.Type, forKey key: K) throws -> Int16 {
        let v = try requireValue(forKey: key)
        guard let i = valueAsInt(v), let r = Int16(exactly: i) else { throw decoder.typeMismatch(Int16.self, found: v) }
        return r
    }

    func decode(_ type: Int32.Type, forKey key: K) throws -> Int32 {
        let v = try requireValue(forKey: key)
        guard let i = valueAsInt(v), let r = Int32(exactly: i) else { throw decoder.typeMismatch(Int32.self, found: v) }
        return r
    }

    func decode(_ type: Int64.Type, forKey key: K) throws -> Int64 {
        let v = try requireValue(forKey: key)
        guard let i = valueAsInt(v), let r = Int64(exactly: i) else { throw decoder.typeMismatch(Int64.self, found: v) }
        return r
    }

    func decode(_ type: UInt.Type, forKey key: K) throws -> UInt {
        let v = try requireValue(forKey: key)
        guard let u = valueAsUInt(v), let r = UInt(exactly: u) else { throw decoder.typeMismatch(UInt.self, found: v) }
        return r
    }

    func decode(_ type: UInt8.Type, forKey key: K) throws -> UInt8 {
        let v = try requireValue(forKey: key)
        guard let u = valueAsUInt(v), let r = UInt8(exactly: u) else { throw decoder.typeMismatch(UInt8.self, found: v) }
        return r
    }

    func decode(_ type: UInt16.Type, forKey key: K) throws -> UInt16 {
        let v = try requireValue(forKey: key)
        guard let u = valueAsUInt(v), let r = UInt16(exactly: u) else { throw decoder.typeMismatch(UInt16.self, found: v) }
        return r
    }

    func decode(_ type: UInt32.Type, forKey key: K) throws -> UInt32 {
        let v = try requireValue(forKey: key)
        guard let u = valueAsUInt(v), let r = UInt32(exactly: u) else { throw decoder.typeMismatch(UInt32.self, found: v) }
        return r
    }

    func decode(_ type: UInt64.Type, forKey key: K) throws -> UInt64 {
        let v = try requireValue(forKey: key)
        guard let u = valueAsUInt(v) else { throw decoder.typeMismatch(UInt64.self, found: v) }
        return u
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: K) throws -> T {
        let v = try requireValue(forKey: key)
        if type is Date.Type {
            return try valueAsDate(v, strategy: decoder.dateStrategy) as! T
        }
        if type is Data.Type {
            return try valueAsData(v) as! T
        }
        if type is Decimal.Type {
            return try valueAsDecimal(v) as! T
        }
        let child = decoder.makeChild(value: v, path: decoder.codingPath + [key])
        return try T(from: child)
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: K) throws -> KeyedDecodingContainer<NestedKey> {
        let v = try requireValue(forKey: key)
        guard case .map(let e) = v else {
            throw CBORCodableError(kind: .typeMismatch("map"), codingPath: decoder.pathStrings + [key.stringValue])
        }
        let child = decoder.makeChild(value: v, path: decoder.codingPath + [key])
        return KeyedDecodingContainer(KeyedDecodingContainerImpl<NestedKey>(decoder: child, entries: e))
    }

    func nestedUnkeyedContainer(forKey key: K) throws -> UnkeyedDecodingContainer {
        let v = try requireValue(forKey: key)
        guard case .array(let items) = v else {
            throw CBORCodableError(kind: .typeMismatch("array"), codingPath: decoder.pathStrings + [key.stringValue])
        }
        let child = decoder.makeChild(value: v, path: decoder.codingPath + [key])
        return UnkeyedDecodingContainerImpl(decoder: child, items: items)
    }

    func superDecoder() throws -> Decoder {
        let child = decoder.makeChild(value: decoder.value, path: decoder.codingPath)
        return child
    }

    func superDecoder(forKey key: K) throws -> Decoder {
        let v = try requireValue(forKey: key)
        let child = decoder.makeChild(value: v, path: decoder.codingPath + [key])
        return child
    }
}

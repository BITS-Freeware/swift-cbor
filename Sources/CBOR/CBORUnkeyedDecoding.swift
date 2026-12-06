import Foundation

final class UnkeyedDecodingContainerImpl: UnkeyedDecodingContainer {
    let decoder: CBORDecoder
    let items: [Value]
    private var index = 0
    private var lastIndex = 0

    var codingPath: [CodingKey] { decoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { decoder.userInfo }
    var count: Int? { items.count }
    var currentIndex: Int { index }
    var isAtEnd: Bool { index >= items.count }

    init(decoder: CBORDecoder, items: [Value]) {
        self.decoder = decoder
        self.items = items
    }

    private func requireValue() throws -> Value {
        guard index < items.count else {
            throw CBORCodableError(kind: .valueNotFound, codingPath: decoder.pathStrings + [String(index)])
        }
        lastIndex = index
        index += 1
        return items[lastIndex]
    }

    private func childPath() -> [CodingKey] {
        decoder.codingPath + [_IntKey(index: lastIndex)]
    }

    func decodeNil() throws -> Bool {
        let v = try requireValue()
        if case .null = v { return true }
        return false
    }

    func decode(_ type: Bool.Type) throws -> Bool {
        let v = try requireValue()
        switch v {
        case .trueValue: return true
        case .falseValue: return false
        default: throw decoder.typeMismatch(Bool.self, found: v)
        }
    }

    func decode(_ type: String.Type) throws -> String {
        let v = try requireValue()
        if case .text(let s) = v { return s }
        throw decoder.typeMismatch(String.self, found: v)
    }

    func decode(_ type: Double.Type) throws -> Double {
        let v = try requireValue()
        guard let d = numberAsDouble(v) else { throw decoder.typeMismatch(Double.self, found: v) }
        return d
    }

    func decode(_ type: Float.Type) throws -> Float {
        let v = try requireValue()
        guard let d = numberAsDouble(v) else { throw decoder.typeMismatch(Float.self, found: v) }
        return Float(d)
    }

    func decode(_ type: Int.Type) throws -> Int {
        let v = try requireValue()
        guard let i = valueAsInt(v) else { throw decoder.typeMismatch(Int.self, found: v) }
        return i
    }

    func decode(_ type: Int8.Type) throws -> Int8 {
        let v = try requireValue()
        guard let i = valueAsInt(v), let r = Int8(exactly: i) else { throw decoder.typeMismatch(Int8.self, found: v) }
        return r
    }

    func decode(_ type: Int16.Type) throws -> Int16 {
        let v = try requireValue()
        guard let i = valueAsInt(v), let r = Int16(exactly: i) else { throw decoder.typeMismatch(Int16.self, found: v) }
        return r
    }

    func decode(_ type: Int32.Type) throws -> Int32 {
        let v = try requireValue()
        guard let i = valueAsInt(v), let r = Int32(exactly: i) else { throw decoder.typeMismatch(Int32.self, found: v) }
        return r
    }

    func decode(_ type: Int64.Type) throws -> Int64 {
        let v = try requireValue()
        guard let i = valueAsInt(v), let r = Int64(exactly: i) else { throw decoder.typeMismatch(Int64.self, found: v) }
        return r
    }

    func decode(_ type: UInt.Type) throws -> UInt {
        let v = try requireValue()
        guard let u = valueAsUInt(v), let r = UInt(exactly: u) else { throw decoder.typeMismatch(UInt.self, found: v) }
        return r
    }

    func decode(_ type: UInt8.Type) throws -> UInt8 {
        let v = try requireValue()
        guard let u = valueAsUInt(v), let r = UInt8(exactly: u) else { throw decoder.typeMismatch(UInt8.self, found: v) }
        return r
    }

    func decode(_ type: UInt16.Type) throws -> UInt16 {
        let v = try requireValue()
        guard let u = valueAsUInt(v), let r = UInt16(exactly: u) else { throw decoder.typeMismatch(UInt16.self, found: v) }
        return r
    }

    func decode(_ type: UInt32.Type) throws -> UInt32 {
        let v = try requireValue()
        guard let u = valueAsUInt(v), let r = UInt32(exactly: u) else { throw decoder.typeMismatch(UInt32.self, found: v) }
        return r
    }

    func decode(_ type: UInt64.Type) throws -> UInt64 {
        let v = try requireValue()
        guard let u = valueAsUInt(v) else { throw decoder.typeMismatch(UInt64.self, found: v) }
        return u
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let v = try requireValue()
        if type is Date.Type {
            return try valueAsDate(v, strategy: decoder.dateStrategy) as! T
        }
        if type is Data.Type {
            return try valueAsData(v) as! T
        }
        if type is Decimal.Type {
            return try valueAsDecimal(v) as! T
        }
        let child = decoder.makeChild(value: v, path: childPath())
        return try T(from: child)
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        let v = try requireValue()
        guard case .map(let e) = v else {
            throw CBORCodableError(kind: .typeMismatch("map"), codingPath: decoder.pathStrings)
        }
        let child = decoder.makeChild(value: v, path: childPath())
        return KeyedDecodingContainer(KeyedDecodingContainerImpl<NestedKey>(decoder: child, entries: e))
    }

    func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer {
        let v = try requireValue()
        guard case .array(let items) = v else {
            throw CBORCodableError(kind: .typeMismatch("array"), codingPath: decoder.pathStrings)
        }
        let child = decoder.makeChild(value: v, path: childPath())
        return UnkeyedDecodingContainerImpl(decoder: child, items: items)
    }

    func superDecoder() throws -> Decoder {
        let v = try requireValue()
        let child = decoder.makeChild(value: v, path: childPath())
        return child
    }
}

/// A `CodingKey` for array indices.
struct _IntKey: CodingKey {
    let key: Int
    init(index: Int) { self.key = index }
    init(stringValue: String) { self.key = Int(stringValue) ?? 0 }
    init?(intValue: Int) { self.key = intValue }
    var stringValue: String { String(key) }
    var intValue: Int? { key }
}

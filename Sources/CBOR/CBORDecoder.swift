import Foundation

/// Decodes CBOR into Swift `Codable` values.
///
/// `CBORDecoder` is the inverse of `CBOREncoder`. Map keys are read either by
/// their `CodingKeys` name (the default) or by their integer raw value.
public struct CBORDecoder: Decoder {

    /// How a `Date` is decoded.
    public enum DateDecodingStrategy {
        /// Tag 0 with an RFC 3339 text string.
        case tag0
        /// Tag 1 with epoch seconds as a float.
        case tag1
        /// A plain number: seconds since the reference date (2001-01-01).
        case plain
    }

    /// How map keys are read.
    public enum KeyStrategy {
        /// Keys are the `CodingKeys` names (text).
        case byName
        /// Keys are the `CodingKeys` integer raw values (COSE/CWT style).
        case byIntegerCodingKeys
    }

    /// The CBOR value at the current position.
    let value: Value
    let dateStrategy: DateDecodingStrategy
    let keyStrategy: KeyStrategy
    public var codingPath: [CodingKey]
    public var userInfo: [CodingUserInfoKey: Any]

    /// Create a decoder with the given strategies.
    public init(dateDecodingStrategy: DateDecodingStrategy = .tag0,
                keyStrategy: KeyStrategy = .byName) {
        self.value = .null
        self.dateStrategy = dateDecodingStrategy
        self.keyStrategy = keyStrategy
        self.codingPath = []
        self.userInfo = [:]
    }

    private init(value: Value,
                 dateStrategy: DateDecodingStrategy,
                 keyStrategy: KeyStrategy,
                 codingPath: [CodingKey],
                 userInfo: [CodingUserInfoKey: Any]) {
        self.value = value
        self.dateStrategy = dateStrategy
        self.keyStrategy = keyStrategy
        self.codingPath = codingPath
        self.userInfo = userInfo
    }

    // MARK: - Public API

    /// Decode a `Codable` value from CBOR bytes.
    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decode(type, from: [UInt8](data))
    }

    /// Decode a `Codable` value from a CBOR byte array.
    public func decode<T: Decodable>(_ type: T.Type, from bytes: [UInt8]) throws -> T {
        let v = try CBORValueDecoder().decode(bytes).value
        if type is Date.Type {
            return try valueAsDate(v, strategy: dateStrategy) as! T
        }
        if type is Data.Type {
            return try valueAsData(v) as! T
        }
        if type is Decimal.Type {
            return try valueAsDecimal(v) as! T
        }
        let child = CBORDecoder(value: v,
                                dateStrategy: dateStrategy,
                                keyStrategy: keyStrategy,
                                codingPath: [],
                                userInfo: userInfo)
        return try T(from: child)
    }

    // MARK: - Decoder protocol

    public func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .map(let entries) = value else {
            throw CBORCodableError(kind: .typeMismatch("map"), codingPath: pathStrings)
        }
        return KeyedDecodingContainer(KeyedDecodingContainerImpl<Key>(decoder: self, entries: entries))
    }

    public func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        guard case .array(let items) = value else {
            throw CBORCodableError(kind: .typeMismatch("array"), codingPath: pathStrings)
        }
        return UnkeyedDecodingContainerImpl(decoder: self, items: items)
    }

    public func singleValueContainer() throws -> SingleValueDecodingContainer {
        return SingleValueDecodingContainerImpl(decoder: self)
    }

    // MARK: - Internals

    var pathStrings: [String] { codingPath.map { $0.stringValue } }

    func makeChild(value: Value, path: [CodingKey]) -> CBORDecoder {
        CBORDecoder(value: value,
                    dateStrategy: dateStrategy,
                    keyStrategy: keyStrategy,
                    codingPath: path,
                    userInfo: userInfo)
    }

    func typeMismatch<T>(_ type: T.Type, found: Value) -> CBORCodableError {
        CBORCodableError(kind: .typeMismatch(String(describing: T.self)), codingPath: pathStrings)
    }
}

/// A CBOR byte string as `Data`.
func valueAsData(_ v: Value) throws -> Data {
    guard case .bytes(let b) = v else {
        throw CBORCodableError(kind: .invalidData, codingPath: [])
    }
    return Data(b)
}

// MARK: - Containers

private struct SingleValueDecodingContainerImpl: SingleValueDecodingContainer {
    let decoder: CBORDecoder

    var codingPath: [CodingKey] { decoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { decoder.userInfo }

    init(decoder: CBORDecoder) { self.decoder = decoder }

    func decodeNil() -> Bool {
        if case .null = decoder.value { return true }
        return false
    }

    func decode(_ type: Bool.Type) throws -> Bool {
        switch decoder.value {
        case .trueValue: return true
        case .falseValue: return false
        default: throw decoder.typeMismatch(Bool.self, found: decoder.value)
        }
    }

    func decode(_ type: String.Type) throws -> String {
        if case .text(let s) = decoder.value { return s }
        throw decoder.typeMismatch(String.self, found: decoder.value)
    }

    func decode(_ type: Double.Type) throws -> Double {
        guard let d = numberAsDouble(decoder.value) else {
            throw decoder.typeMismatch(Double.self, found: decoder.value)
        }
        return d
    }

    func decode(_ type: Float.Type) throws -> Float {
        guard let d = numberAsDouble(decoder.value) else {
            throw decoder.typeMismatch(Float.self, found: decoder.value)
        }
        return Float(d)
    }

    func decode(_ type: Int.Type) throws -> Int {
        guard let i = valueAsInt(decoder.value) else {
            throw decoder.typeMismatch(Int.self, found: decoder.value)
        }
        return i
    }

    func decode(_ type: Int8.Type) throws -> Int8 {
        guard let i = valueAsInt(decoder.value), let r = Int8(exactly: i) else {
            throw decoder.typeMismatch(Int8.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: Int16.Type) throws -> Int16 {
        guard let i = valueAsInt(decoder.value), let r = Int16(exactly: i) else {
            throw decoder.typeMismatch(Int16.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: Int32.Type) throws -> Int32 {
        guard let i = valueAsInt(decoder.value), let r = Int32(exactly: i) else {
            throw decoder.typeMismatch(Int32.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: Int64.Type) throws -> Int64 {
        guard let i = valueAsInt(decoder.value), let r = Int64(exactly: i) else {
            throw decoder.typeMismatch(Int64.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: UInt.Type) throws -> UInt {
        guard let u = valueAsUInt(decoder.value), let r = UInt(exactly: u) else {
            throw decoder.typeMismatch(UInt.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: UInt8.Type) throws -> UInt8 {
        guard let u = valueAsUInt(decoder.value), let r = UInt8(exactly: u) else {
            throw decoder.typeMismatch(UInt8.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: UInt16.Type) throws -> UInt16 {
        guard let u = valueAsUInt(decoder.value), let r = UInt16(exactly: u) else {
            throw decoder.typeMismatch(UInt16.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: UInt32.Type) throws -> UInt32 {
        guard let u = valueAsUInt(decoder.value), let r = UInt32(exactly: u) else {
            throw decoder.typeMismatch(UInt32.self, found: decoder.value)
        }
        return r
    }

    func decode(_ type: UInt64.Type) throws -> UInt64 {
        guard let u = valueAsUInt(decoder.value) else {
            throw decoder.typeMismatch(UInt64.self, found: decoder.value)
        }
        return u
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        if type is Date.Type {
            return try valueAsDate(decoder.value, strategy: decoder.dateStrategy) as! T
        }
        if type is Data.Type {
            return try valueAsData(decoder.value) as! T
        }
        if type is Decimal.Type {
            return try valueAsDecimal(decoder.value) as! T
        }
        let child = decoder.makeChild(value: decoder.value, path: decoder.codingPath)
        return try T(from: child)
    }
}

/// A CBOR value as a `UInt64`, or nil if it is not a non-negative integer.
func valueAsUInt(_ v: Value) -> UInt64? {
    if case .uint(let u) = v { return u }
    return nil
}

private struct KeyedDecodingContainerImpl<K: CodingKey>: KeyedDecodingContainerProtocol {
    let decoder: CBORDecoder
    let entries: [(key: Value, value: Value)]

    var codingPath: [CodingKey] { decoder.codingPath }
    var userInfo: [CodingUserInfoKey: Any] { decoder.userInfo }

    init(decoder: CBORDecoder, entries: [(key: Value, value: Value)]) {
        self.decoder = decoder
        self.entries = entries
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
        let target = keyAsValue(key)
        for e in entries where e.key == target {
            return e.value
        }
        return nil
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
                if n == UInt64.max { return nil }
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

private final class UnkeyedDecodingContainerImpl: UnkeyedDecodingContainer {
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

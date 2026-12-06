import Foundation

/// Decodes CBOR into Swift `Codable` values.
///
/// `CBORDecoder` is the inverse of `CBOREncoder`. Map keys are read either by
/// their `CodingKeys` name (the default) or by their integer raw value.
public struct CBORDecoder: Decoder {

    /// How a `Date` is decoded.
    public enum DateDecodingStrategy: Sendable {
        /// Tag 0 with an RFC 3339 text string.
        case tag0
        /// Tag 1 with epoch seconds as a float.
        case tag1
        /// A plain number: seconds since the reference date (2001-01-01).
        case plain
    }

    /// How map keys are read.
    public enum KeyStrategy: Sendable {
        /// Keys are the `CodingKeys` names (text).
        case byName
        /// Keys are the `CodingKeys` integer raw values (COSE/CWT style).
        case byIntegerCodingKeys
    }

    /// The CBOR value at the current position.
    let value: Value
    let dateStrategy: DateDecodingStrategy
    let keyStrategy: KeyStrategy
    /// Limits applied when parsing the bytes (nesting depth, input size).
    let limits: CBORValueDecoder.Limits
    public var codingPath: [CodingKey]
    public var userInfo: [CodingUserInfoKey: Any]

    /// Create a decoder with the given strategies.
    public init(dateDecodingStrategy: DateDecodingStrategy = .tag0,
                keyStrategy: KeyStrategy = .byName,
                limits: CBORValueDecoder.Limits = CBORValueDecoder.Limits()) {
        self.value = .null
        self.dateStrategy = dateDecodingStrategy
        self.keyStrategy = keyStrategy
        self.limits = limits
        self.codingPath = []
        self.userInfo = [:]
    }

    private init(value: Value,
                 dateStrategy: DateDecodingStrategy,
                 keyStrategy: KeyStrategy,
                 limits: CBORValueDecoder.Limits,
                 codingPath: [CodingKey],
                 userInfo: [CodingUserInfoKey: Any]) {
        self.value = value
        self.dateStrategy = dateStrategy
        self.keyStrategy = keyStrategy
        self.limits = limits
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
        let v = try CBORValueDecoder(limits: limits).decode(bytes).value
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
                                limits: limits,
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
                    limits: limits,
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


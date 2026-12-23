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
    let value: CBORValue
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

    /// A decoder for a value inside the one that `parent` decodes.
    private init(parent: CBORDecoder, value: CBORValue, codingPath: [CodingKey]) {
        self.value = value
        self.dateStrategy = parent.dateStrategy
        self.keyStrategy = parent.keyStrategy
        self.limits = parent.limits
        self.codingPath = codingPath
        self.userInfo = parent.userInfo
    }

    // MARK: - Public API

    /// Decode a `Codable` value from CBOR bytes.
    public func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decode(type, from: [UInt8](data))
    }

    /// Decode a `Codable` value from a CBOR byte array, which holds one item
    /// and nothing else. To read items that follow each other, use
    /// `CBORStreamDecoder` or `CBORValueDecoder`, which says where one ends.
    public func decode<T: Decodable>(_ type: T.Type, from bytes: [UInt8]) throws -> T {
        var value = try CBORValueDecoder(limits: limits).decodeOnly(bytes)
        // Tag 55799 only marks the data as CBOR.
        while let content = CBORTags.selfDescribed(from: value) { value = content }
        return try decode(type, value, nil)
    }

    // MARK: - Decoder protocol

    public func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .map(let entries) = value else {
            throw error(.typeMismatch("map"), nil)
        }
        return KeyedDecodingContainer(KeyedDecodingContainerImpl<Key>(decoder: self, entries: entries))
    }

    public func unkeyedContainer() throws -> UnkeyedDecodingContainer {
        guard case .array(let items) = value else {
            throw error(.typeMismatch("array"), nil)
        }
        return UnkeyedDecodingContainerImpl(decoder: self, items: items)
    }

    public func singleValueContainer() throws -> SingleValueDecodingContainer {
        return SingleValueDecodingContainerImpl(decoder: self)
    }

    // MARK: - Internals

    /// The error for the value at `key` in this one, or for this one.
    func error(_ kind: CBORCodableError.Kind, _ key: CodingKey?) -> CBORCodableError {
        CBORCodableError(kind: kind, codingPath: (codingPath + (key.map { [$0] } ?? [])).map(\.stringValue))
    }

    func child(_ value: CBORValue, _ key: CodingKey?) -> CBORDecoder {
        CBORDecoder(parent: self, value: value, codingPath: codingPath + (key.map { [$0] } ?? []))
    }

    /// `undefined` is no value to Swift either.
    static func isNil(_ value: CBORValue) -> Bool {
        switch value {
        case .null, .undefined: return true
        default: return false
        }
    }

    func bool(_ value: CBORValue, _ key: CodingKey?) throws -> Bool {
        switch value {
        case .trueValue: return true
        case .falseValue: return false
        default: throw error(.typeMismatch("Bool"), key)
        }
    }

    func string(_ value: CBORValue, _ key: CodingKey?) throws -> String {
        guard case .text(let text) = value else { throw error(.typeMismatch("String"), key) }
        return text
    }

    func double(_ value: CBORValue, _ key: CodingKey?) throws -> Double {
        guard let number = numberAsDouble(value) else { throw error(.typeMismatch("Double"), key) }
        return number
    }

    func float(_ value: CBORValue, _ key: CodingKey?) throws -> Float {
        guard let number = numberAsDouble(value), !number.isFinite || Float(number).isFinite else {
            throw error(.typeMismatch("Float"), key)
        }
        return Float(number)
    }

    func integer<T: FixedWidthInteger>(_ value: CBORValue, _ key: CodingKey?) throws -> T {
        guard let number: T = CBOR.integer(from: value) else {
            throw error(.typeMismatch(String(describing: T.self)), key)
        }
        return number
    }

    /// Decode `value`, intercepting `Date`, `Data`, and `Decimal`, whose own
    /// decoding is made for JSON.
    func decode<T: Decodable>(_ type: T.Type, _ value: CBORValue, _ key: CodingKey?) throws -> T {
        if type == Date.self {
            guard let date = date(value) else { throw error(.invalidDate, key) }
            return date as! T
        }
        if type == Data.self {
            guard case .bytes(let bytes) = value else { throw error(.invalidData, key) }
            return Data(bytes) as! T
        }
        if type == Decimal.self {
            guard let decimal = try? DecimalValue.read(value) else { throw error(.invalidDecimal, key) }
            return decimal as! T
        }
        return try T(from: child(value, key))
    }

    private func date(_ value: CBORValue) -> Date? {
        switch dateStrategy {
        case .tag0: return CBORTags.dateTime(from: value).flatMap(DateText.read)
        case .tag1: return CBORTags.epoch(from: value).map(Date.init(timeIntervalSince1970:))
        case .plain: return numberAsDouble(value).map(Date.init(timeIntervalSinceReferenceDate:))
        }
    }
}

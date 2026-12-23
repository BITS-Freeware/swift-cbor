import Foundation

struct UnkeyedDecodingContainerImpl: UnkeyedDecodingContainer {
    let decoder: CBORDecoder
    let items: [CBORValue]
    private(set) var currentIndex = 0

    var codingPath: [CodingKey] { decoder.codingPath }
    var count: Int? { items.count }
    var isAtEnd: Bool { currentIndex >= items.count }

    init(decoder: CBORDecoder, items: [CBORValue]) {
        self.decoder = decoder
        self.items = items
    }

    /// Reads the current item with `body`, and moves on only if that works.
    private mutating func next<T>(_ body: (CBORDecoder, CBORValue, CodingKey) throws -> T) throws -> T {
        let key = IndexKey(currentIndex)
        guard !isAtEnd else { throw decoder.error(.valueNotFound, key) }
        let result = try body(decoder, items[currentIndex], key)
        currentIndex += 1
        return result
    }

    /// Moves on only if the current item is nil, as the protocol asks.
    mutating func decodeNil() throws -> Bool {
        guard !isAtEnd else { throw decoder.error(.valueNotFound, IndexKey(currentIndex)) }
        guard CBORDecoder.isNil(items[currentIndex]) else { return false }
        currentIndex += 1
        return true
    }

    mutating func decode(_ type: Bool.Type) throws -> Bool { try next { try $0.bool($1, $2) } }
    mutating func decode(_ type: String.Type) throws -> String { try next { try $0.string($1, $2) } }
    mutating func decode(_ type: Double.Type) throws -> Double { try next { try $0.double($1, $2) } }
    mutating func decode(_ type: Float.Type) throws -> Float { try next { try $0.float($1, $2) } }
    mutating func decode(_ type: Int.Type) throws -> Int { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: Int8.Type) throws -> Int8 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: Int16.Type) throws -> Int16 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: Int32.Type) throws -> Int32 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: Int64.Type) throws -> Int64 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: UInt.Type) throws -> UInt { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 { try next { try $0.integer($1, $2) } }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 { try next { try $0.integer($1, $2) } }
    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T { try next { try $0.decode(type, $1, $2) } }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        try next { try $0.child($1, $2).container(keyedBy: type) }
    }

    mutating func nestedUnkeyedContainer() throws -> UnkeyedDecodingContainer {
        try next { try $0.child($1, $2).unkeyedContainer() }
    }

    mutating func superDecoder() throws -> Decoder { try next { $0.child($1, $2) } }
}

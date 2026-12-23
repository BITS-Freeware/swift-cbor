import Foundation

/// Decodes CBOR item by item from a source that delivers bytes in chunks,
/// without loading the whole input into memory at once.
///
/// Feed bytes with `feed(_:)` and pull items with `next()`. `next()` returns
/// the next complete item, or `nil` when the buffer does not yet hold a whole
/// item (feed more bytes and try again). When the source is exhausted, call
/// `finish()` to make sure no item was left half-fed; it throws
/// `CBORDecodingError(kind: .truncated)` if it was.
///
/// The decoder reuses `CBORValueDecoder.decodeItem`, so it accepts exactly the
/// same input the bulk decoder does and enforces the same `limits`.
/// `limits.maxInputBytes` bounds the size of each item: if an item is larger
/// than it, or still incomplete once more than that many of its bytes are
/// buffered, `next()` throws `CBORDecodingError(kind: .sizeLimitExceeded)`,
/// so a peer cannot make the buffer grow without bound. The `offset` of an
/// error counts from the first byte ever fed.
///
/// A partial item is scanned incrementally (see `ItemScanner`) and decoded
/// once it is complete, so the total work is linear in the bytes fed however
/// they are split into chunks.
public struct CBORStreamDecoder: Sendable {
    private let core: CBORValueDecoder
    private var buffer: [UInt8]
    /// Index in `buffer` of the first byte not yet consumed. Consumed bytes
    /// are dropped only once they are at least half the buffer, so draining
    /// many small items costs linear time overall.
    private var start: Int
    /// The number of bytes fed that are no longer in `buffer`.
    private var dropped = 0
    /// Progress through the pending item, kept between calls so that each
    /// `next()` looks only at newly fed bytes.
    private var scanner: ItemScanner

    public init(limits: CBORValueDecoder.Limits = CBORValueDecoder.Limits()) {
        self.core = CBORValueDecoder(limits: limits)
        self.buffer = []
        self.start = 0
        self.scanner = ItemScanner()
    }

    /// Add a chunk of bytes to the buffer.
    public mutating func feed(_ chunk: [UInt8]) {
        buffer.append(contentsOf: chunk)
    }

    /// Add a chunk of bytes to the buffer.
    public mutating func feed(_ chunk: Data) {
        buffer.append(contentsOf: chunk)
    }

    /// Decode the next complete item from the buffer.
    ///
    /// - Returns: the decoded item, or `nil` if the buffer does not yet hold a
    ///   whole item (feed more bytes and call again).
    /// - Throws: a `CBORDecodingError` for a genuine syntax error in the bytes
    ///   already fed (a truncated item is *not* an error here — it just means
    ///   more data is needed).
    public mutating func next() throws -> CBORValue? {
        dropConsumedBytes()
        guard start < buffer.count else {
            return nil
        }
        // An item that is still incomplete past `maxInputBytes`, or that holds
        // a string longer than that, is refused; a peer must not be able to
        // make the buffer grow without end.
        let sizeError = CBORDecodingError(kind: .sizeLimitExceeded, offset: dropped + start)
        let maxBytes = core.limits.maxInputBytes
        switch scanner.scan(buffer, from: start, maxDepth: core.limits.maxDepth, maxBytes: maxBytes) {
        case .tooLong: throw sizeError
        case .incomplete:
            guard buffer.count - start <= maxBytes else { throw sizeError }
            return nil
        case .complete, .decodeNow: break
        }
        // The item is complete, or malformed: decode it once, from its start.
        var p = start
        do {
            let value = try core.decodeItem(&p, buffer, depth: 0)
            guard p - start <= maxBytes else { throw sizeError }
            start = p
            scanner = ItemScanner()
            return value
        } catch let error as CBORDecodingError where error.kind != .sizeLimitExceeded {
            throw CBORDecodingError(kind: error.kind, offset: dropped + error.offset)
        }
    }

    /// Signal that no more bytes will be fed.
    ///
    /// - Throws: `CBORDecodingError(kind: .truncated)` if a partial item is
    ///   still in the buffer.
    public mutating func finish() throws {
        guard start == buffer.count else {
            throw CBORDecodingError(kind: .truncated, offset: dropped + buffer.count)
        }
    }

    /// Drop consumed bytes once they make up at least half the buffer.
    private mutating func dropConsumedBytes() {
        if start > 0 && start >= buffer.count - start {
            buffer.removeFirst(start)
            dropped += start
            start = 0
        }
    }

    /// Decode every item in the file at `url`, reading it in `chunkSize`
    /// byte chunks so the whole file is never held in memory at once.
    ///
    /// - Returns: all the items, in order.
    public static func decodeItems(
        fromFile url: URL,
        chunkSize: Int = 65_536,
        limits: CBORValueDecoder.Limits = CBORValueDecoder.Limits()
    ) throws -> [CBORValue] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var decoder = CBORStreamDecoder(limits: limits)
        var out: [CBORValue] = []
        while true {
            let chunk = handle.readData(ofLength: chunkSize)
            if !chunk.isEmpty {
                decoder.feed(chunk)
            }
            while let value = try decoder.next() {
                out.append(value)
            }
            if chunk.isEmpty {
                break
            }
        }
        try decoder.finish()
        return out
    }
}

extension CBORStreamDecoder {
    /// Decode every item in an `AsyncSequence` of `Data` chunks, one at a
    /// time, without holding the whole input.
    ///
    /// The sequence is consumed as it arrives; each complete item is yielded
    /// as soon as its bytes are present.
    public static func items<S: AsyncSequence>(
        from source: S,
        limits: CBORValueDecoder.Limits = CBORValueDecoder.Limits()
    ) -> CBORAsyncItems<S> where S.Element == Data {
        CBORAsyncItems(source: source, limits: limits)
    }
}

/// An `AsyncSequence` of `CBORValue` produced by streaming a byte `AsyncSequence`
/// through a `CBORStreamDecoder`.
public struct CBORAsyncItems<S: AsyncSequence>: AsyncSequence where S.Element == Data {
    public typealias Element = CBORValue
    public typealias AsyncIterator = CBORAsyncItemsIterator<S>
    private let source: S
    private let limits: CBORValueDecoder.Limits

    init(source: S, limits: CBORValueDecoder.Limits) {
        self.source = source
        self.limits = limits
    }

    public func makeAsyncIterator() -> CBORAsyncItemsIterator<S> {
        CBORAsyncItemsIterator(source: source, limits: limits)
    }
}

public struct CBORAsyncItemsIterator<S: AsyncSequence>: AsyncIteratorProtocol where S.Element == Data {
    public typealias Element = CBORValue
    private var iterator: S.AsyncIterator
    private var decoder: CBORStreamDecoder

    init(source: S, limits: CBORValueDecoder.Limits) {
        self.iterator = source.makeAsyncIterator()
        self.decoder = CBORStreamDecoder(limits: limits)
    }

    public mutating func next() async throws -> CBORValue? {
        while true {
            // Return a complete item as soon as one is buffered.
            if let value = try decoder.next() {
                return value
            }
            // The buffer does not yet hold a whole item: pull more bytes.
            guard let chunk = try await iterator.next() else {
                // Source exhausted: make sure nothing is left half-fed.
                try decoder.finish()
                return nil
            }
            decoder.feed(chunk)
            // Loop back and try to decode again.
        }
    }
}

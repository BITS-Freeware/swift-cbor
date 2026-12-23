import Foundation
import XCTest
@testable import CBOR

/// M7: streaming decode. The core Done-when is that feeding every vector
/// split at every byte boundary yields the same values as the bulk decoder.
final class StreamDecoderTests: XCTestCase {

    /// Feed `bytes` to a stream decoder one byte at a time (the finest
    /// possible split) and return the decoded items.
    private func streamOneByteAtATime(_ bytes: [UInt8]) throws -> [CBORValue] {
        var decoder = CBORStreamDecoder()
        var out: [CBORValue] = []
        for b in bytes {
            decoder.feed([b])
            while let v = try decoder.next() {
                out.append(v)
            }
        }
        try decoder.finish()
        return out
    }

    /// Feed `bytes` in chunks of `size` and return the decoded items.
    private func streamInChunks(_ bytes: [UInt8], size: Int) throws -> [CBORValue] {
        var decoder = CBORStreamDecoder()
        var out: [CBORValue] = []
        var i = 0
        while i < bytes.count {
            let end = min(i + size, bytes.count)
            decoder.feed(Array(bytes[i..<end]))
            while let v = try decoder.next() {
                out.append(v)
            }
            i = end
        }
        try decoder.finish()
        return out
    }

    /// The Done-when: every vector, split at every byte boundary, decodes to
    /// the same value the bulk decoder produces.
    func testEveryVectorSplitAtEveryByteBoundary() throws {
        let vectors = try VectorHarness.loadVectors()
        let bulk = CBORValueDecoder()
        var failures: Set<String> = []
        for v in vectors where v.decoded != nil {
            guard let expected = v.decoded?.cborValue else { continue }
            let bytes = VectorHarness.hexToBytes(v.hex)
            // Bulk decode is the reference.
            do {
                let (bulkValue, _) = try bulk.decode(bytes)
                // One byte at a time.
                let streamed = try streamOneByteAtATime(bytes)
                if streamed.count != 1 || streamed[0] != bulkValue || streamed[0] != expected {
                    failures.insert(v.hex)
                }
            } catch {
                failures.insert(v.hex)
            }
        }
        XCTAssertEqual(failures, Self.expectedFailures,
                       "stream failures \(failures.sorted()) != expected \(Self.expectedFailures.sorted())")
    }

    /// Chunk sizes that do not line up with item boundaries: 1, 2, 3, 7 and
    /// the whole length. Each must give the same value as the bulk decoder.
    func testEveryVectorAtSeveralChunkSizes() throws {
        let vectors = try VectorHarness.loadVectors()
        let bulk = CBORValueDecoder()
        var failures: Set<String> = []
        for v in vectors where v.decoded != nil {
            guard let expected = v.decoded?.cborValue else { continue }
            let bytes = VectorHarness.hexToBytes(v.hex)
            do {
                let (bulkValue, _) = try bulk.decode(bytes)
                for size in [1, 2, 3, 7, bytes.count] {
                    let streamed = try streamInChunks(bytes, size: size)
                    if streamed.count != 1 || streamed[0] != bulkValue || streamed[0] != expected {
                        failures.insert("\(v.hex)@\(size)")
                    }
                }
            } catch {
                failures.insert(v.hex)
            }
        }
        XCTAssertEqual(failures, Self.expectedFailures,
                       "stream failures \(failures.sorted()) != expected \(Self.expectedFailures.sorted())")
    }

    /// A stream of several items back to back (concatenated) decodes to each
    /// item in order, even when split mid-item.
    func testMultipleItemsBackToBack() throws {
        let items: [CBORValue] = [
            .uint(1),
            .text("hello"),
            .map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .falseValue)]),
            .array([.uint(1), .uint(2), .uint(3)]),
            .bytes([0x01, 0x02, 0x03]),
            .trueValue,
        ]
        let encoder = CBORValueEncoder(mode: .preferred)
        var all: [UInt8] = []
        for it in items {
            all.append(contentsOf: try encoder.encode(it))
        }
        // Feed one byte at a time.
        let streamed = try streamOneByteAtATime(all)
        XCTAssertEqual(streamed, items)
    }

    /// A partial item left in the buffer at the end is a truncation error.
    func testTrailingPartialItemThrows() {
        // Encode a uint, then drop its last byte.
        let full = try! CBORValueEncoder(mode: .preferred).encode(.uint(300)) // 18 2c
        let truncated = Array(full.dropLast())
        var decoder = CBORStreamDecoder()
        decoder.feed(truncated)
        XCTAssertNil(try? decoder.next(), "incomplete item must not decode")
        XCTAssertThrowsError(try decoder.finish()) { error in
            guard let e = error as? CBORDecodingError, e.kind == .truncated else {
                return XCTFail("expected truncated, got \(error)")
            }
        }
    }

    /// A genuine syntax error (reserved additional info) is reported even in
    /// streaming mode.
    func testSyntaxErrorInStream() {
        // 0x1C is major type 0 (uint) with additional info 28, which is
        // reserved (no 16/32/64-bit payload of that size exists). It must be
        // rejected, not silently decoded.
        var decoder = CBORStreamDecoder()
        decoder.feed([0x1C])
        XCTAssertThrowsError(try decoder.next()) { error in
            guard let e = error as? CBORDecodingError else {
                return XCTFail("expected CBORDecodingError, got \(error)")
            }
            XCTAssertEqual(e.kind, .reservedAdditionalInfo)
        }
    }

    /// The FileHandle path decodes a file of concatenated items.
    func testDecodeItemsFromFile() throws {
        let items: [CBORValue] = [
            .uint(7),
            .text("file"),
            .map([(key: .text("k"), value: .uint(9))]),
        ]
        let encoder = CBORValueEncoder(mode: .preferred)
        var all: [UInt8] = []
        for it in items {
            all.append(contentsOf: try encoder.encode(it))
        }
        let dir = FileManager.default.temporaryDirectory
        let url = dir.appendingPathComponent("cbor-stream-\(UUID().uuidString).bin")
        try Data(all).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let decoded = try CBORStreamDecoder.decodeItems(fromFile: url, chunkSize: 3)
        XCTAssertEqual(decoded, items)
    }

    /// The AsyncSequence path decodes items from a stream of Data chunks.
    func testDecodeItemsFromAsyncSequence() async throws {
        let items: [CBORValue] = [
            .uint(1),
            .text("async"),
            .array([.uint(1), .uint(2)]),
        ]
        let encoder = CBORValueEncoder(mode: .preferred)
        var all: [UInt8] = []
        for it in items {
            all.append(contentsOf: try encoder.encode(it))
        }
        // Split into 2-byte chunks.
        var chunks: [Data] = []
        var i = 0
        while i < all.count {
            let end = min(i + 2, all.count)
            chunks.append(Data(all[i..<end]))
            i = end
        }
        var collected: [CBORValue] = []
        for try await value in CBORStreamDecoder.items(from: ArrayAsyncSequence(elements: chunks)) {
            collected.append(value)
        }
        XCTAssertEqual(collected, items)
    }
}

/// A minimal `AsyncSequence` over an array of `Data`, for testing the
/// streaming API without a real network source.
struct ArrayAsyncSequence: AsyncSequence {
    typealias Element = Data
    typealias AsyncIterator = ArrayAsyncIterator
    var elements: [Data]
    func makeAsyncIterator() -> ArrayAsyncIterator {
        ArrayAsyncIterator(elements: elements)
    }
}

struct ArrayAsyncIterator: AsyncIteratorProtocol {
    typealias Element = Data
    var elements: [Data]
    mutating func next() async throws -> Data? {
        elements.isEmpty ? nil : elements.removeFirst()
    }
}

extension StreamDecoderTests {
    /// Vectors that the streaming decoder is expected to fail on at M7.
    /// With the M2 decoder complete, none — every constructable vector
    /// streams to the same value as the bulk decoder.
    static let expectedFailures: Set<String> = []
}

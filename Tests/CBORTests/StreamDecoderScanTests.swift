import Foundation
import XCTest
@testable import CBOR

/// The stream decoder must give the bulk decoder's result for every split
/// of the input, report errors in a partial item as soon as their bytes
/// arrive, and do work linear in the input however it is chunked.
final class StreamDecoderScanTests: XCTestCase {

    /// Feed `chunks` and collect items; returns the items and the first error.
    private func stream(_ chunks: [[UInt8]],
                        limits: CBORValueDecoder.Limits = .init()) -> (items: [CBORValue], error: CBORDecodingError?) {
        var decoder = CBORStreamDecoder(limits: limits)
        var items: [CBORValue] = []
        do {
            for chunk in chunks {
                decoder.feed(chunk)
                while let v = try decoder.next() { items.append(v) }
            }
            try decoder.finish()
        } catch {
            return (items, error as? CBORDecodingError)
        }
        return (items, nil)
    }

    func testEveryVectorSplitAtEveryByteBoundary() throws {
        // Unlike StreamDecoderTests, this covers the vectors with only a
        // diagnostic form too (tags, floats, simple values).
        let refused = DiagnosticConformanceTests.notWellFormedUnderRFC8949
        var checked = 0
        for v in try VectorHarness.loadVectors() where !refused.contains(v.hex) {
            let bytes = VectorHarness.hexToBytes(v.hex)
            let expected = try CBORValueDecoder().decode(bytes).value
            checked += 1
            let byByte = stream(bytes.map { [$0] })
            XCTAssertNil(byByte.error, v.hex)
            XCTAssertEqual(byByte.items, [expected], v.hex)
            for cut in 0...bytes.count {
                let split = stream([Array(bytes[..<cut]), Array(bytes[cut...])])
                XCTAssertNil(split.error, "\(v.hex) cut at \(cut)")
                XCTAssertEqual(split.items, [expected], "\(v.hex) cut at \(cut)")
            }
        }
        XCTAssertEqual(checked, 81)
    }

    func testErrorsInAPartialItemAreReportedAtOnce() {
        let cases: [([UInt8], CBORDecodingError.Kind)] = [
            ([0x82, 0x1C], .reservedAdditionalInfo),        // reserved ai inside an array
            ([0x82, 0x61, 0xFF], .invalidUTF8),             // bad text inside an array
            ([0x82, 0xFF], .breakOutsideIndefinite),        // break in a definite array
            ([0xBF, 0x01, 0xFF], .breakOutsideIndefinite),  // break where a map value is due
            ([0x5F, 0x01], .reservedAdditionalInfo),        // wrong chunk type
            ([0x7F, 0x7F], .reservedAdditionalInfo),        // nested indefinite chunk
            ([0x82, 0xF8, 0x10], .reservedAdditionalInfo),  // two-byte simple below 32
        ]
        for (bytes, kind) in cases {
            var decoder = CBORStreamDecoder()
            decoder.feed(bytes)
            XCTAssertThrowsError(try decoder.next(), "\(bytes)") { error in
                XCTAssertEqual((error as? CBORDecodingError)?.kind, kind, "\(bytes)")
            }
        }
        // Depth is checked as the heads arrive, for tags and containers alike.
        for head: UInt8 in [0x81, 0x9F, 0xA1, 0xC1] {
            var decoder = CBORStreamDecoder(limits: .init(maxDepth: 5, maxInputBytes: 1 << 20))
            decoder.feed([UInt8](repeating: head, count: 6))
            XCTAssertThrowsError(try decoder.next()) { error in
                XCTAssertEqual((error as? CBORDecodingError)?.kind, .depthLimitExceeded)
            }
        }
    }

    func testIncompleteItemsWaitForMoreBytes() throws {
        let partials: [[UInt8]] = [[0x9F, 0x01], [0x5F, 0x41], [0xBF, 0x01], [0xC1], [0x19, 0x01],
                                   [0x7F, 0x62, 0xC3], [0x82, 0x01], [0x5A, 0x3F, 0xFF, 0xFF, 0xFF], [0x9B, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]]
        for bytes in partials {
            var decoder = CBORStreamDecoder()
            decoder.feed(bytes)
            XCTAssertNil(try decoder.next(), "\(bytes)")
            XCTAssertNil(try decoder.next(), "\(bytes)")
        }
    }

    func testStringsLongerThanAnItemMayBeAreRefusedAtOnce() throws {
        for bytes: [UInt8] in [[0x5B, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF], [0x7A, 0x40, 0, 0, 1], [0x81, 0x7F, 0x7A, 0x40, 0, 0, 1]] {
            var decoder = CBORStreamDecoder()
            decoder.feed(bytes)
            XCTAssertThrowsError(try decoder.next()) { XCTAssertEqual(($0 as? CBORDecodingError)?.kind, .sizeLimitExceeded) }
        }
    }

    func testErrorOffsetsCountFromTheFirstByte() throws {
        var decoder = CBORStreamDecoder()
        for _ in 0..<1000 {
            decoder.feed([0x82, 0x01, 0x02])
            XCTAssertNotNil(try decoder.next())
        }
        decoder.feed([0x82, 0x01])
        XCTAssertThrowsError(try decoder.finish()) { XCTAssertEqual(($0 as? CBORDecodingError)?.offset, 3002) }
        decoder.feed([0x1C])
        XCTAssertThrowsError(try decoder.next()) { XCTAssertEqual(($0 as? CBORDecodingError)?.offset, 3003) }
    }

    func testMaxInputBytesCountsOnlyThePendingItem() throws {
        let limits = CBORValueDecoder.Limits(maxDepth: 10, maxInputBytes: 10)
        var decoder = CBORStreamDecoder(limits: limits)
        decoder.feed([UInt8](repeating: 0x01, count: 50) + [0x4A] + [UInt8](repeating: 0, count: 9))
        for _ in 0..<50 { XCTAssertEqual(try decoder.next(), .uint(1)) }
        XCTAssertNil(try decoder.next())              // 10 of 11 bytes buffered
        decoder.feed([0])
        XCTAssertThrowsError(try decoder.next()) { error in   // 11 > 10
            XCTAssertEqual((error as? CBORDecodingError)?.kind, .sizeLimitExceeded)
        }
    }

    func testWholeItemLargerThanMaxInputBytesThrows() throws {
        var decoder = CBORStreamDecoder(limits: CBORValueDecoder.Limits(maxDepth: 10, maxInputBytes: 10))
        decoder.feed([0x01, 0x4A] + [UInt8](repeating: 0, count: 10))   // 1 byte, then 11 bytes
        XCTAssertEqual(try decoder.next(), .uint(1))
        XCTAssertThrowsError(try decoder.next()) { error in
            XCTAssertEqual((error as? CBORDecodingError)?.kind, .sizeLimitExceeded)
        }
    }

    func testDrainingALargeBufferIsLinear() throws {
        let n = 250_000
        var decoder = CBORStreamDecoder()
        decoder.feed([UInt8](repeating: 0x01, count: n))
        let start = Date()
        var count = 0
        while try decoder.next() != nil { count += 1 }
        try decoder.finish()
        XCTAssertEqual(count, n)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testTricklingALargeItemIsLinear() throws {
        let item = CBORValue.array((0..<20_000).map { i in
            i % 2 == 0 ? .uint(UInt64(i)) : .map([(key: .text("k"), value: .tag(1, .array([.null])))])
        })
        let bytes = try CBORValueEncoder().encode(item)
        var decoder = CBORStreamDecoder()
        let start = Date()
        var got: [CBORValue] = []
        for b in bytes {
            decoder.feed([b])
            if let v = try decoder.next() { got.append(v) }
        }
        XCTAssertEqual(got, [item])
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}

import XCTest
@testable import CBOR

/// Text strings must decode to exactly the code points that were encoded,
/// and ill-formed UTF-8 must be refused (RFC 8949 section 3.1, major type 3).
final class TextStringTests: XCTestCase {

    private func roundTrip(_ s: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let bytes = try CBORValueEncoder().encode(.text(s))
        let back = try CBORValueDecoder().decode(bytes).value
        guard case .text(let t) = back else { return XCTFail("not text", file: file, line: line) }
        XCTAssertEqual(Array(t.utf8), Array(s.utf8), file: file, line: line)
    }

    func testByteOrderMarkIsKept() throws {
        try roundTrip("\u{FEFF}")
        try roundTrip("\u{FEFF}abc")
        try roundTrip("a\u{FEFF}")
        // 7f 63 ef bb bf ff: an indefinite text string whose one chunk is U+FEFF.
        let v = try CBORValueDecoder().decode([0x7F, 0x63, 0xEF, 0xBB, 0xBF, 0xFF]).value
        XCTAssertEqual(v, .text("\u{FEFF}"))
        if case .text(let t) = v { XCTAssertEqual(Array(t.utf8), [0xEF, 0xBB, 0xBF]) }
    }

    func testCombiningMarksAndAstralCharactersAreKeptByteForByte() throws {
        try roundTrip("e\u{301}")
        try roundTrip("\u{E9}")
        try roundTrip("\u{1F600}\u{0}\u{7F}\u{80}\u{7FF}\u{800}\u{FFFF}\u{10000}\u{10FFFF}")
    }

    func testIllFormedUTF8IsRefused() {
        // Surrogate, overlong, above U+10FFFF, lone continuation, truncated sequence.
        for hex in ["63eda080", "62c0af", "64f4908080", "6180", "62e282"] {
            XCTAssertThrowsError(try CBORValueDecoder().decode(VectorHarness.hexToBytes(hex)), hex) { error in
                XCTAssertEqual((error as? CBORDecodingError)?.kind, .invalidUTF8, hex)
            }
        }
    }

    func testChunkMayNotSplitACodePoint() {
        // RFC 8949 section 3.2.3: each chunk of an indefinite-length text
        // string is itself a text string, so "é" (c3 a9) cannot be split.
        XCTAssertThrowsError(try CBORValueDecoder().decode(VectorHarness.hexToBytes("7f61c361a9ff"))) { error in
            XCTAssertEqual((error as? CBORDecodingError)?.kind, .invalidUTF8)
        }
        XCTAssertEqual(try CBORValueDecoder().decode(VectorHarness.hexToBytes("7f62c3a96161ff")).value,
                       .text("\u{E9}a"))
    }
}

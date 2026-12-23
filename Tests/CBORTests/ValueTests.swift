import XCTest
import CBOR

final class ValueTests: XCTestCase {

    // MARK: - Every major type

    func testUint() {
        XCTAssertEqual(CBORValue.uint(0), CBORValue.uint(0))
        XCTAssertEqual(CBORValue.uint(1), CBORValue.uint(1))
        XCTAssertEqual(CBORValue.uint(23), CBORValue.uint(23))
        XCTAssertEqual(CBORValue.uint(24), CBORValue.uint(24))
        XCTAssertEqual(CBORValue.uint(0xFF), CBORValue.uint(0xFF))
        XCTAssertEqual(CBORValue.uint(0xFFFF), CBORValue.uint(0xFFFF))
        XCTAssertEqual(CBORValue.uint(0xFFFFFFFF), CBORValue.uint(0xFFFFFFFF))
        XCTAssertEqual(CBORValue.uint(UInt64.max), CBORValue.uint(UInt64.max))
    }

    func testNegint() {
        // negint(n) = -(n+1)
        XCTAssertEqual(CBORValue.negint(0), CBORValue.negint(0))   // -1
        XCTAssertEqual(CBORValue.negint(1), CBORValue.negint(1))   // -2
        XCTAssertEqual(CBORValue.negint(23), CBORValue.negint(23)) // -24
        XCTAssertEqual(CBORValue.negint(24), CBORValue.negint(24)) // -25
        XCTAssertEqual(CBORValue.negint(0xFF), CBORValue.negint(0xFF))
        XCTAssertEqual(CBORValue.negint(0xFFFF), CBORValue.negint(0xFFFF))
        XCTAssertEqual(CBORValue.negint(0xFFFFFFFF), CBORValue.negint(0xFFFFFFFF))
        XCTAssertEqual(CBORValue.negint(UInt64.max), CBORValue.negint(UInt64.max)) // -(2^64)
    }

    func testBytes() {
        XCTAssertEqual(CBORValue.bytes([]), CBORValue.bytes([]))
        XCTAssertEqual(CBORValue.bytes([0x01, 0x02, 0x03]), CBORValue.bytes([0x01, 0x02, 0x03]))
        XCTAssertNotEqual(CBORValue.bytes([0x01]), CBORValue.bytes([0x01, 0x02]))
        XCTAssertNotEqual(CBORValue.bytes([0x01, 0x02]), CBORValue.bytes([0x02, 0x01]))
    }

    func testText() {
        XCTAssertEqual(CBORValue.text(""), CBORValue.text(""))
        XCTAssertEqual(CBORValue.text("hello"), CBORValue.text("hello"))
        XCTAssertNotEqual(CBORValue.text("hello"), CBORValue.text("world"))
        XCTAssertNotEqual(CBORValue.text("a"), CBORValue.text("ab"))
    }

    func testArray() {
        XCTAssertEqual(CBORValue.array([]), CBORValue.array([]))
        XCTAssertEqual(CBORValue.array([.uint(1), .uint(2)]), CBORValue.array([.uint(1), .uint(2)]))
        XCTAssertNotEqual(CBORValue.array([.uint(1)]), CBORValue.array([.uint(1), .uint(2)]))
        XCTAssertNotEqual(CBORValue.array([.uint(1), .uint(2)]), CBORValue.array([.uint(2), .uint(1)]))
    }

    func testMap() {
        XCTAssertEqual(CBORValue.map([]), CBORValue.map([]))
        let m1 = CBORValue.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(2))])
        let m2 = CBORValue.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(2))])
        XCTAssertEqual(m1, m2)
        let m3 = CBORValue.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(3))])
        XCTAssertNotEqual(m1, m3)
        let m4 = CBORValue.map([(key: .text("a"), value: .uint(1))])
        XCTAssertNotEqual(m1, m4)
    }

    func testTag() {
        XCTAssertEqual(CBORValue.tag(0, .text("2013-03-21T20:04:00Z")),
                        CBORValue.tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertNotEqual(CBORValue.tag(0, .text("a")), CBORValue.tag(1, .text("a")))
        XCTAssertNotEqual(CBORValue.tag(0, .text("a")), CBORValue.tag(0, .text("b")))
    }

    func testSimple() {
        XCTAssertEqual(CBORValue.simple(0), CBORValue.simple(0))
        XCTAssertEqual(CBORValue.simple(21), CBORValue.simple(21))
        XCTAssertEqual(CBORValue.simple(23), CBORValue.simple(23))
        XCTAssertEqual(CBORValue.simple(255), CBORValue.simple(255))
        XCTAssertNotEqual(CBORValue.simple(0), CBORValue.simple(1))
    }

    func testBooleans() {
        XCTAssertEqual(CBORValue.falseValue, CBORValue.falseValue)
        XCTAssertEqual(CBORValue.trueValue, CBORValue.trueValue)
        XCTAssertNotEqual(CBORValue.falseValue, CBORValue.trueValue)
    }

    func testNullAndUndefined() {
        XCTAssertEqual(CBORValue.null, CBORValue.null)
        XCTAssertEqual(CBORValue.undefined, CBORValue.undefined)
        XCTAssertNotEqual(CBORValue.null, CBORValue.undefined)
    }

    func testHalf() {
        XCTAssertEqual(CBORValue.half(0.5), CBORValue.half(0.5))
        XCTAssertEqual(CBORValue.half(1.0), CBORValue.half(1.0))
        XCTAssertEqual(CBORValue.half(-1.0), CBORValue.half(-1.0))
        XCTAssertNotEqual(CBORValue.half(0.5), CBORValue.half(1.0))
    }

    func testSingle() {
        XCTAssertEqual(CBORValue.single(0.5), CBORValue.single(0.5))
        XCTAssertEqual(CBORValue.single(1.0), CBORValue.single(1.0))
        XCTAssertEqual(CBORValue.single(-1.0), CBORValue.single(-1.0))
        XCTAssertNotEqual(CBORValue.single(0.5), CBORValue.single(1.0))
    }

    func testDouble() {
        XCTAssertEqual(CBORValue.double(0.5), CBORValue.double(0.5))
        XCTAssertEqual(CBORValue.double(1.0), CBORValue.double(1.0))
        XCTAssertEqual(CBORValue.double(-1.0), CBORValue.double(-1.0))
        XCTAssertNotEqual(CBORValue.double(0.5), CBORValue.double(1.0))
    }

    // MARK: - Integer edge cases

    func testIntegerBoundaries() {
        // 0 is the boundary between uint and negint
        XCTAssertNotEqual(CBORValue.uint(0), CBORValue.negint(0)) // 0 != -1
        // 23/24 boundary (1-byte vs 2-byte encoding)
        XCTAssertEqual(CBORValue.uint(23), CBORValue.uint(23))
        XCTAssertEqual(CBORValue.uint(24), CBORValue.uint(24))
        XCTAssertNotEqual(CBORValue.uint(23), CBORValue.uint(24))
        // -24/-25 boundary
        XCTAssertEqual(CBORValue.negint(23), CBORValue.negint(23)) // -24
        XCTAssertEqual(CBORValue.negint(24), CBORValue.negint(24)) // -25
        XCTAssertNotEqual(CBORValue.negint(23), CBORValue.negint(24))
    }

    func testIntegerMaxValues() {
        XCTAssertEqual(CBORValue.uint(UInt64.max), CBORValue.uint(UInt64.max)) // 2^64 - 1
        XCTAssertEqual(CBORValue.negint(UInt64.max), CBORValue.negint(UInt64.max)) // -(2^64)
    }

    // MARK: - Float edge cases

    func testFloatZero() {
        // -0.0 == 0.0 per RFC 8949 §5.6.1
        XCTAssertEqual(CBORValue.double(-0.0), CBORValue.double(0.0))
        XCTAssertEqual(CBORValue.single(-0.0), CBORValue.single(0.0))
        XCTAssertEqual(CBORValue.half(-0.0), CBORValue.half(0.0))
        // Cross-precision zero
        XCTAssertEqual(CBORValue.half(0.0), CBORValue.double(0.0))
        XCTAssertEqual(CBORValue.single(-0.0), CBORValue.double(0.0))
    }

    func testFloatInfinity() {
        XCTAssertEqual(CBORValue.double(.infinity), CBORValue.double(.infinity))
        XCTAssertEqual(CBORValue.double(-.infinity), CBORValue.double(-.infinity))
        XCTAssertNotEqual(CBORValue.double(.infinity), CBORValue.double(-.infinity))
        XCTAssertEqual(CBORValue.single(.infinity), CBORValue.single(.infinity))
        XCTAssertEqual(CBORValue.half(.infinity), CBORValue.half(.infinity))
        // Cross-precision infinity
        XCTAssertEqual(CBORValue.half(.infinity), CBORValue.double(.infinity))
        XCTAssertEqual(CBORValue.single(-.infinity), CBORValue.double(-.infinity))
    }

    func testFloatNaN() {
        // Same-precision NaNs with the same significand are equal
        let nan1 = CBORValue.double(.nan)
        let nan2 = CBORValue.double(.nan)
        XCTAssertEqual(nan1, nan2)
        XCTAssertEqual(nan1.hashValue, nan2.hashValue)
    }

    func testFloatNaNCrossPrecision() {
        // RFC 8949 §5.6.1: NaN values are equivalent if they have the same
        // significand after zero-extending both significands at the right to 64 bits.
        //
        // The canonical NaNs (the ones used in the RFC examples) all have a
        // payload whose most-significant bit is set and the rest zero:
        //   half:   0x7e00 → payload 0x200 → 0x200 << 54 = 0x8000000000000000
        //   single: 0x7fc00000 → payload 0x400000 → 0x400000 << 41 = 0x8000000000000000
        //   double: 0x7ff8000000000000 → payload 0x8000000000000 → 0x8000000000000 << 12 = 0x8000000000000000
        // All three zero-extend to the same 64-bit value, so they ARE equal.
        let halfCanon = CBORValue.half(Float16(bitPattern: 0x7e00))
        let singleCanon = CBORValue.single(Float32(bitPattern: 0x7fc00000))
        let doubleCanon = CBORValue.double(Double(bitPattern: 0x7ff8000000000000))
        XCTAssertEqual(halfCanon, singleCanon)
        XCTAssertEqual(halfCanon, doubleCanon)
        XCTAssertEqual(singleCanon, doubleCanon)
        XCTAssertEqual(halfCanon.hashValue, singleCanon.hashValue)
        XCTAssertEqual(halfCanon.hashValue, doubleCanon.hashValue)

        // NaNs with different payloads zero-extend to different 64-bit values,
        // so they are NOT equal.
        let halfA = CBORValue.half(Float16(bitPattern: 0x7e01))   // payload 0x201
        let singleB = CBORValue.single(Float32(bitPattern: 0x7fc00001)) // payload 0x400001
        let doubleC = CBORValue.double(Double(bitPattern: 0x7ff8000000000001)) // payload 0x8000000000001
        XCTAssertNotEqual(halfA, singleB)
        XCTAssertNotEqual(halfA, doubleC)
        XCTAssertNotEqual(singleB, doubleC)

        // A NaN and a non-NaN are never equal.
        XCTAssertNotEqual(halfCanon, CBORValue.double(1.0))
        XCTAssertNotEqual(halfCanon, CBORValue.double(.infinity))
    }

    func testFloatNaNHashConsistency() {
        // Equal values must have equal hashes
        let a = CBORValue.double(.nan)
        let b = CBORValue.double(.nan)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)

        let c = CBORValue.single(.nan)
        let d = CBORValue.single(.nan)
        XCTAssertEqual(c, d)
        XCTAssertEqual(c.hashValue, d.hashValue)

        let e = CBORValue.half(.nan)
        let f = CBORValue.half(.nan)
        XCTAssertEqual(e, f)
        XCTAssertEqual(e.hashValue, f.hashValue)
    }

    func testFloatSubnormal() {
        // Smallest positive subnormal double
        let minSubnormal = Double.leastNonzeroMagnitude
        XCTAssertEqual(CBORValue.double(minSubnormal), CBORValue.double(minSubnormal))
        XCTAssertNotEqual(CBORValue.double(minSubnormal), CBORValue.double(0.0))
    }

    func testFloatLargestFinite() {
        let max = Double.greatestFiniteMagnitude
        XCTAssertEqual(CBORValue.double(max), CBORValue.double(max))
        XCTAssertNotEqual(CBORValue.double(max), CBORValue.double(.infinity))
    }

    // MARK: - Cross-type distinctness (RFC 8949 §5.6.1)

    func testIntegerDistinctFromFloat() {
        // "numerically equivalent integer and floating-point values are distinct"
        XCTAssertNotEqual(CBORValue.uint(1), CBORValue.double(1.0))
        XCTAssertNotEqual(CBORValue.uint(1), CBORValue.single(1.0))
        XCTAssertNotEqual(CBORValue.uint(1), CBORValue.half(1.0))
        XCTAssertNotEqual(CBORValue.negint(0), CBORValue.double(-1.0)) // -1 != -1.0
        XCTAssertNotEqual(CBORValue.uint(0), CBORValue.double(0.0))
    }

    func testTextDistinctFromBytes() {
        // "text strings are distinct from byte strings, even if composed of the same bytes"
        XCTAssertNotEqual(CBORValue.text("a"), CBORValue.bytes([0x61]))
    }

    func testSimpleDistinctFromInteger() {
        // "a simple value 2 is not equivalent to an integer 2"
        XCTAssertNotEqual(CBORValue.simple(2), CBORValue.uint(2))
    }

    func testArrayDistinctFromMap() {
        // "an array is never equivalent to a map"
        XCTAssertNotEqual(CBORValue.array([.uint(1)]), CBORValue.map([(key: .text("a"), value: .uint(1))]))
    }

    func testTaggedDistinctFromUntagged() {
        // "A tagged value is distinct from an untagged value"
        XCTAssertNotEqual(CBORValue.tag(0, .uint(1)), CBORValue.uint(1))
        XCTAssertNotEqual(CBORValue.tag(0, .uint(1)), CBORValue.tag(1, .uint(1)))
    }

    // MARK: - Cross-precision float equality

    func testCrossPrecisionFloatEquality() {
        // Same numeric value, different precision → equal
        XCTAssertEqual(CBORValue.half(1.0), CBORValue.single(1.0))
        XCTAssertEqual(CBORValue.half(1.0), CBORValue.double(1.0))
        XCTAssertEqual(CBORValue.single(1.0), CBORValue.double(1.0))
        XCTAssertEqual(CBORValue.half(0.5), CBORValue.double(0.5))
        XCTAssertEqual(CBORValue.half(-1.0), CBORValue.double(-1.0))
    }

    func testCrossPrecisionFloatInequality() {
        // Different numeric values → not equal regardless of precision
        XCTAssertNotEqual(CBORValue.half(0.5), CBORValue.double(1.0))
        XCTAssertNotEqual(CBORValue.single(1.0), CBORValue.double(2.0))
    }

    // MARK: - Hash consistency

    func testHashConsistency() {
        // Equal values must have equal hashes
        let pairs: [(CBORValue, CBORValue)] = [
            (.uint(0), .uint(0)),
            (.uint(42), .uint(42)),
            (.negint(0), .negint(0)),
            (.bytes([1, 2, 3]), .bytes([1, 2, 3])),
            (.text("hello"), .text("hello")),
            (.array([.uint(1), .uint(2)]), .array([.uint(1), .uint(2)])),
            (.map([(key: .text("a"), value: .uint(1))]), .map([(key: .text("a"), value: .uint(1))])),
            (.tag(0, .text("x")), .tag(0, .text("x"))),
            (.simple(23), .simple(23)),
            (.falseValue, .falseValue),
            (.trueValue, .trueValue),
            (.null, .null),
            (.undefined, .undefined),
            (.half(1.5), .half(1.5)),
            (.single(1.5), .single(1.5)),
            (.double(1.5), .double(1.5)),
            // Cross-precision
            (.half(1.0), .double(1.0)),
            (.single(1.0), .double(1.0)),
            // -0.0 == 0.0
            (.double(-0.0), .double(0.0)),
            (.single(-0.0), .single(0.0)),
            (.half(-0.0), .half(0.0)),
            // NaN
            (.double(.nan), .double(.nan)),
            (.single(.nan), .single(.nan)),
            (.half(.nan), .half(.nan)),
        ]
        for (a, b) in pairs {
            XCTAssertEqual(a, b, "values should be equal")
            XCTAssertEqual(a.hashValue, b.hashValue, "equal values must hash equally: \(a) vs \(b)")
        }
    }

    func testHashInequality() {
        // Unequal values should (almost certainly) have different hashes
        XCTAssertNotEqual(CBORValue.uint(0).hashValue, CBORValue.uint(1).hashValue)
        XCTAssertNotEqual(CBORValue.uint(0).hashValue, CBORValue.negint(0).hashValue)
        XCTAssertNotEqual(CBORValue.uint(0).hashValue, CBORValue.double(0.0).hashValue)
        XCTAssertNotEqual(CBORValue.text("a").hashValue, CBORValue.bytes([0x61]).hashValue)
    }
}

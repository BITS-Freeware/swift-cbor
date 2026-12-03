import XCTest
import CBOR

final class ValueTests: XCTestCase {

    // MARK: - Every major type

    func testUint() {
        XCTAssertEqual(Value.uint(0), Value.uint(0))
        XCTAssertEqual(Value.uint(1), Value.uint(1))
        XCTAssertEqual(Value.uint(23), Value.uint(23))
        XCTAssertEqual(Value.uint(24), Value.uint(24))
        XCTAssertEqual(Value.uint(0xFF), Value.uint(0xFF))
        XCTAssertEqual(Value.uint(0xFFFF), Value.uint(0xFFFF))
        XCTAssertEqual(Value.uint(0xFFFFFFFF), Value.uint(0xFFFFFFFF))
        XCTAssertEqual(Value.uint(UInt64.max), Value.uint(UInt64.max))
    }

    func testNegint() {
        // negint(n) = -(n+1)
        XCTAssertEqual(Value.negint(0), Value.negint(0))   // -1
        XCTAssertEqual(Value.negint(1), Value.negint(1))   // -2
        XCTAssertEqual(Value.negint(23), Value.negint(23)) // -24
        XCTAssertEqual(Value.negint(24), Value.negint(24)) // -25
        XCTAssertEqual(Value.negint(0xFF), Value.negint(0xFF))
        XCTAssertEqual(Value.negint(0xFFFF), Value.negint(0xFFFF))
        XCTAssertEqual(Value.negint(0xFFFFFFFF), Value.negint(0xFFFFFFFF))
        XCTAssertEqual(Value.negint(UInt64.max), Value.negint(UInt64.max)) // -(2^64)
    }

    func testBytes() {
        XCTAssertEqual(Value.bytes([]), Value.bytes([]))
        XCTAssertEqual(Value.bytes([0x01, 0x02, 0x03]), Value.bytes([0x01, 0x02, 0x03]))
        XCTAssertNotEqual(Value.bytes([0x01]), Value.bytes([0x01, 0x02]))
        XCTAssertNotEqual(Value.bytes([0x01, 0x02]), Value.bytes([0x02, 0x01]))
    }

    func testText() {
        XCTAssertEqual(Value.text(""), Value.text(""))
        XCTAssertEqual(Value.text("hello"), Value.text("hello"))
        XCTAssertNotEqual(Value.text("hello"), Value.text("world"))
        XCTAssertNotEqual(Value.text("a"), Value.text("ab"))
    }

    func testArray() {
        XCTAssertEqual(Value.array([]), Value.array([]))
        XCTAssertEqual(Value.array([.uint(1), .uint(2)]), Value.array([.uint(1), .uint(2)]))
        XCTAssertNotEqual(Value.array([.uint(1)]), Value.array([.uint(1), .uint(2)]))
        XCTAssertNotEqual(Value.array([.uint(1), .uint(2)]), Value.array([.uint(2), .uint(1)]))
    }

    func testMap() {
        XCTAssertEqual(Value.map([]), Value.map([]))
        let m1 = Value.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(2))])
        let m2 = Value.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(2))])
        XCTAssertEqual(m1, m2)
        let m3 = Value.map([(key: .text("a"), value: .uint(1)), (key: .text("b"), value: .uint(3))])
        XCTAssertNotEqual(m1, m3)
        let m4 = Value.map([(key: .text("a"), value: .uint(1))])
        XCTAssertNotEqual(m1, m4)
    }

    func testTag() {
        XCTAssertEqual(Value.tag(0, .text("2013-03-21T20:04:00Z")),
                        Value.tag(0, .text("2013-03-21T20:04:00Z")))
        XCTAssertNotEqual(Value.tag(0, .text("a")), Value.tag(1, .text("a")))
        XCTAssertNotEqual(Value.tag(0, .text("a")), Value.tag(0, .text("b")))
    }

    func testSimple() {
        XCTAssertEqual(Value.simple(0), Value.simple(0))
        XCTAssertEqual(Value.simple(21), Value.simple(21))
        XCTAssertEqual(Value.simple(23), Value.simple(23))
        XCTAssertEqual(Value.simple(255), Value.simple(255))
        XCTAssertNotEqual(Value.simple(0), Value.simple(1))
    }

    func testBooleans() {
        XCTAssertEqual(Value.falseValue, Value.falseValue)
        XCTAssertEqual(Value.trueValue, Value.trueValue)
        XCTAssertNotEqual(Value.falseValue, Value.trueValue)
    }

    func testNullAndUndefined() {
        XCTAssertEqual(Value.null, Value.null)
        XCTAssertEqual(Value.undefined, Value.undefined)
        XCTAssertNotEqual(Value.null, Value.undefined)
    }

    func testHalf() {
        XCTAssertEqual(Value.half(0.5), Value.half(0.5))
        XCTAssertEqual(Value.half(1.0), Value.half(1.0))
        XCTAssertEqual(Value.half(-1.0), Value.half(-1.0))
        XCTAssertNotEqual(Value.half(0.5), Value.half(1.0))
    }

    func testSingle() {
        XCTAssertEqual(Value.single(0.5), Value.single(0.5))
        XCTAssertEqual(Value.single(1.0), Value.single(1.0))
        XCTAssertEqual(Value.single(-1.0), Value.single(-1.0))
        XCTAssertNotEqual(Value.single(0.5), Value.single(1.0))
    }

    func testDouble() {
        XCTAssertEqual(Value.double(0.5), Value.double(0.5))
        XCTAssertEqual(Value.double(1.0), Value.double(1.0))
        XCTAssertEqual(Value.double(-1.0), Value.double(-1.0))
        XCTAssertNotEqual(Value.double(0.5), Value.double(1.0))
    }

    // MARK: - Integer edge cases

    func testIntegerBoundaries() {
        // 0 is the boundary between uint and negint
        XCTAssertNotEqual(Value.uint(0), Value.negint(0)) // 0 != -1
        // 23/24 boundary (1-byte vs 2-byte encoding)
        XCTAssertEqual(Value.uint(23), Value.uint(23))
        XCTAssertEqual(Value.uint(24), Value.uint(24))
        XCTAssertNotEqual(Value.uint(23), Value.uint(24))
        // -24/-25 boundary
        XCTAssertEqual(Value.negint(23), Value.negint(23)) // -24
        XCTAssertEqual(Value.negint(24), Value.negint(24)) // -25
        XCTAssertNotEqual(Value.negint(23), Value.negint(24))
    }

    func testIntegerMaxValues() {
        XCTAssertEqual(Value.uint(UInt64.max), Value.uint(UInt64.max)) // 2^64 - 1
        XCTAssertEqual(Value.negint(UInt64.max), Value.negint(UInt64.max)) // -(2^64)
    }

    // MARK: - Float edge cases

    func testFloatZero() {
        // -0.0 == 0.0 per RFC 8949 §3.3.2
        XCTAssertEqual(Value.double(-0.0), Value.double(0.0))
        XCTAssertEqual(Value.single(-0.0), Value.single(0.0))
        XCTAssertEqual(Value.half(-0.0), Value.half(0.0))
        // Cross-precision zero
        XCTAssertEqual(Value.half(0.0), Value.double(0.0))
        XCTAssertEqual(Value.single(-0.0), Value.double(0.0))
    }

    func testFloatInfinity() {
        XCTAssertEqual(Value.double(.infinity), Value.double(.infinity))
        XCTAssertEqual(Value.double(-.infinity), Value.double(-.infinity))
        XCTAssertNotEqual(Value.double(.infinity), Value.double(-.infinity))
        XCTAssertEqual(Value.single(.infinity), Value.single(.infinity))
        XCTAssertEqual(Value.half(.infinity), Value.half(.infinity))
        // Cross-precision infinity
        XCTAssertEqual(Value.half(.infinity), Value.double(.infinity))
        XCTAssertEqual(Value.single(-.infinity), Value.double(-.infinity))
    }

    func testFloatNaN() {
        // Same-precision NaNs with the same significand are equal
        let nan1 = Value.double(.nan)
        let nan2 = Value.double(.nan)
        XCTAssertEqual(nan1, nan2)
        XCTAssertEqual(nan1.hashValue, nan2.hashValue)
    }

    func testFloatNaNCrossPrecision() {
        // RFC 8949 §3.3.2: NaN values are equivalent if they have the same
        // significand after zero-extending both significands at the right to 64 bits.
        //
        // The canonical NaNs (the ones used in the RFC examples) all have a
        // payload whose most-significant bit is set and the rest zero:
        //   half:   0x7e00 → payload 0x200 → 0x200 << 54 = 0x8000000000000000
        //   single: 0x7fc00000 → payload 0x400000 → 0x400000 << 41 = 0x8000000000000000
        //   double: 0x7ff8000000000000 → payload 0x8000000000000 → 0x8000000000000 << 12 = 0x8000000000000000
        // All three zero-extend to the same 64-bit value, so they ARE equal.
        let halfCanon = Value.half(Float16(bitPattern: 0x7e00))
        let singleCanon = Value.single(Float32(bitPattern: 0x7fc00000))
        let doubleCanon = Value.double(Double(bitPattern: 0x7ff8000000000000))
        XCTAssertEqual(halfCanon, singleCanon)
        XCTAssertEqual(halfCanon, doubleCanon)
        XCTAssertEqual(singleCanon, doubleCanon)
        XCTAssertEqual(halfCanon.hashValue, singleCanon.hashValue)
        XCTAssertEqual(halfCanon.hashValue, doubleCanon.hashValue)

        // NaNs with different payloads zero-extend to different 64-bit values,
        // so they are NOT equal.
        let halfA = Value.half(Float16(bitPattern: 0x7e01))   // payload 0x201
        let singleB = Value.single(Float32(bitPattern: 0x7fc00001)) // payload 0x400001
        let doubleC = Value.double(Double(bitPattern: 0x7ff8000000000001)) // payload 0x8000000000001
        XCTAssertNotEqual(halfA, singleB)
        XCTAssertNotEqual(halfA, doubleC)
        XCTAssertNotEqual(singleB, doubleC)

        // A NaN and a non-NaN are never equal.
        XCTAssertNotEqual(halfCanon, Value.double(1.0))
        XCTAssertNotEqual(halfCanon, Value.double(.infinity))
    }

    func testFloatNaNHashConsistency() {
        // Equal values must have equal hashes
        let a = Value.double(.nan)
        let b = Value.double(.nan)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.hashValue, b.hashValue)

        let c = Value.single(.nan)
        let d = Value.single(.nan)
        XCTAssertEqual(c, d)
        XCTAssertEqual(c.hashValue, d.hashValue)

        let e = Value.half(.nan)
        let f = Value.half(.nan)
        XCTAssertEqual(e, f)
        XCTAssertEqual(e.hashValue, f.hashValue)
    }

    func testFloatSubnormal() {
        // Smallest positive subnormal double
        let minSubnormal = Double.leastNonzeroMagnitude
        XCTAssertEqual(Value.double(minSubnormal), Value.double(minSubnormal))
        XCTAssertNotEqual(Value.double(minSubnormal), Value.double(0.0))
    }

    func testFloatLargestFinite() {
        let max = Double.greatestFiniteMagnitude
        XCTAssertEqual(Value.double(max), Value.double(max))
        XCTAssertNotEqual(Value.double(max), Value.double(.infinity))
    }

    // MARK: - Cross-type distinctness (RFC 8949 §3.3.2)

    func testIntegerDistinctFromFloat() {
        // "numerically equivalent integer and floating-point values are distinct"
        XCTAssertNotEqual(Value.uint(1), Value.double(1.0))
        XCTAssertNotEqual(Value.uint(1), Value.single(1.0))
        XCTAssertNotEqual(Value.uint(1), Value.half(1.0))
        XCTAssertNotEqual(Value.negint(0), Value.double(-1.0)) // -1 != -1.0
        XCTAssertNotEqual(Value.uint(0), Value.double(0.0))
    }

    func testTextDistinctFromBytes() {
        // "text strings are distinct from byte strings, even if composed of the same bytes"
        XCTAssertNotEqual(Value.text("a"), Value.bytes([0x61]))
    }

    func testSimpleDistinctFromInteger() {
        // "a simple value 2 is not equivalent to an integer 2"
        XCTAssertNotEqual(Value.simple(2), Value.uint(2))
    }

    func testArrayDistinctFromMap() {
        // "an array is never equivalent to a map"
        XCTAssertNotEqual(Value.array([.uint(1)]), Value.map([(key: .text("a"), value: .uint(1))]))
    }

    func testTaggedDistinctFromUntagged() {
        // "A tagged value is distinct from an untagged value"
        XCTAssertNotEqual(Value.tag(0, .uint(1)), Value.uint(1))
        XCTAssertNotEqual(Value.tag(0, .uint(1)), Value.tag(1, .uint(1)))
    }

    // MARK: - Cross-precision float equality

    func testCrossPrecisionFloatEquality() {
        // Same numeric value, different precision → equal
        XCTAssertEqual(Value.half(1.0), Value.single(1.0))
        XCTAssertEqual(Value.half(1.0), Value.double(1.0))
        XCTAssertEqual(Value.single(1.0), Value.double(1.0))
        XCTAssertEqual(Value.half(0.5), Value.double(0.5))
        XCTAssertEqual(Value.half(-1.0), Value.double(-1.0))
    }

    func testCrossPrecisionFloatInequality() {
        // Different numeric values → not equal regardless of precision
        XCTAssertNotEqual(Value.half(0.5), Value.double(1.0))
        XCTAssertNotEqual(Value.single(1.0), Value.double(2.0))
    }

    // MARK: - Hash consistency

    func testHashConsistency() {
        // Equal values must have equal hashes
        let pairs: [(Value, Value)] = [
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
        XCTAssertNotEqual(Value.uint(0).hashValue, Value.uint(1).hashValue)
        XCTAssertNotEqual(Value.uint(0).hashValue, Value.negint(0).hashValue)
        XCTAssertNotEqual(Value.uint(0).hashValue, Value.double(0.0).hashValue)
        XCTAssertNotEqual(Value.text("a").hashValue, Value.bytes([0x61]).hashValue)
    }
}

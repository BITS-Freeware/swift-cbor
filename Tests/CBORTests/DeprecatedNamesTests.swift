import CBOR
import XCTest

final class DeprecatedNamesTests: XCTestCase {
    @available(*, deprecated, message: "Tests the old names.")
    func testOldNamesAreAliases() {
        XCTAssert(Value.self == CBORValue.self)
        XCTAssert(Diagnostic.self == CBORDiagnostic.self)
        XCTAssert(Tags.self == CBORTags.self)
    }
}

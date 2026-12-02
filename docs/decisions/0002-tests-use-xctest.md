# 0002 — Tests use XCTest, not Swift Testing

## Context

The conformance tests were written with the Swift Testing framework
(`@Suite`, `@Test`, `#expect`, `import Testing`). Swift Testing ships with
Swift 6. The Linux CI leg installs Swift 5.10 via `setup-swift@v2`, which has
no `Testing` module, so the test target failed to compile there
(`no such module 'Testing'`). The macOS leg passed because its runner ships a
newer Swift.

## Decision

Write the tests with XCTest (`XCTestCase`, `XCTAssert*`) instead of Swift
Testing. XCTest is available on every supported toolchain (5.10 and 6.x) on
both Apple and Linux, so the test target compiles and runs on the same
toolchain the library claims to support.

## Consequences

- The "Swift 5.10+" floor is honest for tests as well as the library.
- The tests no longer depend on a Swift 6-only framework, so the Linux and
  macOS CI legs use the same test framework.
- The assertion style changes from `#expect` to `XCTAssert*`; the expected
  failure sets and their meaning are unchanged.

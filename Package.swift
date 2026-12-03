// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "swift-cbor",
    platforms: [
        .macOS(.v13),
        .iOS(.v16)
    ],
    products: [
        .library(name: "CBOR", targets: ["CBOR"]),
        .executable(name: "CBORBenchmark", targets: ["CBORBenchmark"])
    ],
    targets: [
        .target(name: "CBOR", path: "Sources/CBOR"),
        .executableTarget(
            name: "CBORBenchmark",
            dependencies: ["CBOR"],
            path: "Sources/CBORBenchmark"
        ),
        .testTarget(
            name: "CBORTests",
            dependencies: ["CBOR"],
            resources: [
                .copy("Conformance/test-vectors/appendix_a.json"),
                .copy("Conformance/test-vectors/SOURCE.md")
            ]
        )
    ]
)

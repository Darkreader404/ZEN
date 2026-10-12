// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ZEN",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ZEN", targets: ["ZenApp"]),
        .executable(name: "ZENChecks", targets: ["ZenChecks"]),
    ],
    targets: [
        .target(name: "ZenCore"),
        .executableTarget(name: "ZenApp", dependencies: ["ZenCore"]),
        // A Foundation-only check harness also runs on Command Line Tools without XCTest.
        .executableTarget(name: "ZenChecks", dependencies: ["ZenCore"], path: "Tests/ZenCoreTests"),
    ]
)

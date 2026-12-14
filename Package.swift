// swift-tools-version:6.0
import PackageDescription

// No test target: the Command Line Tools ship neither XCTest nor the swift-testing macro plugin.
// Pure logic is checked by `notesnav selftest` instead (Sources/notesnav/SelfTest.swift).
let package = Package(
    name: "notesnav",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "notesnav", path: "Sources/notesnav"),
    ],
    swiftLanguageModes: [.v5]
)

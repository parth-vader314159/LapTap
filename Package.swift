// swift-tools-version: 6.0
import Foundation
import PackageDescription

// With only the Command Line Tools installed, Swift Testing lives outside the default search paths.
// (Xcode finds it automatically, so this is a no-op there.)
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let usesCLT = FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework")
    && !FileManager.default.fileExists(atPath: "/Applications/Xcode.app")
let testSwift: [SwiftSetting] = usesCLT ? [.unsafeFlags(["-F", cltFrameworks])] : []
let testLink: [LinkerSetting] = usesCLT ? [.unsafeFlags(["-F", cltFrameworks, "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
                                                         "-Xlinker", "-rpath", "-Xlinker", "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"])] : []

let package = Package(
    name: "LidSense",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "LidSenseCore", targets: ["LidSenseCore"]),
        .executable(name: "LidSense", targets: ["LidSenseApp"]),
        .executable(name: "lidbench", targets: ["lidbench"]),
        .executable(name: "lidrec", targets: ["lidrec"]),
    ],
    targets: [
        // Pure Swift: DSP, detection, features, classification, calibration, configuration.
        // No AppKit, no IOKit — runs identically live, in replay, in the benchmark and in tests.
        .target(name: "LidSenseCore"),
        // IOKit HID motion sensor + lid angle + OS input monitor.
        .target(name: "LidSenseSensors", dependencies: ["LidSenseCore"]),
        // Action execution — knows nothing about detection.
        .target(name: "LidSenseActions", dependencies: ["LidSenseCore"]),
        .executableTarget(name: "LidSenseApp", dependencies: ["LidSenseCore", "LidSenseSensors", "LidSenseActions"]),
        .executableTarget(name: "lidbench", dependencies: ["LidSenseCore"]),
        .executableTarget(name: "lidrec", dependencies: ["LidSenseCore", "LidSenseSensors"]),
        .testTarget(name: "LidSenseCoreTests", dependencies: ["LidSenseCore", "LidSenseActions"],
                    resources: [.copy("Fixtures")], swiftSettings: testSwift, linkerSettings: testLink),
    ]
)

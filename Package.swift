// swift-tools-version: 6.2

import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "skarv",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SkarvCore", swiftSettings: strict),
        .target(name: "CPrivateMacOS", cSettings: [.enableWarning("all"), .treatAllWarnings(as: .error)]),
        .target(name: "SkarvMac", dependencies: ["SkarvCore", "CPrivateMacOS"], swiftSettings: strict),
        .executableTarget(name: "skarv", dependencies: ["SkarvCore", "SkarvMac"], swiftSettings: strict),
        .testTarget(name: "SkarvCoreTests", dependencies: ["SkarvCore"], swiftSettings: strict),
        .testTarget(name: "SkarvMacTests", dependencies: ["SkarvMac"], swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)

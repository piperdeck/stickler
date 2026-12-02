// swift-tools-version: 6.0
import PackageDescription

let settings: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Stickler",
    platforms: [.macOS(.v14)],
    targets: [
        // The note model, parsers and engines, with nothing but Foundation, to share with an iOS app.
        .target(name: "SticklerCore", swiftSettings: settings),
        .target(name: "SticklerKit", dependencies: ["SticklerCore"], swiftSettings: settings),
        .executableTarget(name: "Stickler", dependencies: ["SticklerKit"], swiftSettings: settings),
        // Editor and storage checks: `swift run SticklerChecks`
        .executableTarget(name: "SticklerChecks", dependencies: ["SticklerCore", "SticklerKit"], swiftSettings: settings),
    ]
)

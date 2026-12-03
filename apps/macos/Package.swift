// swift-tools-version: 6.0
import PackageDescription

let settings: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Stickler",
    platforms: [.macOS(.v14)],
    dependencies: [
        // 0.7.2 plus Cursor(bytes:), from our fork through .swiftpm/configuration/mirrors.json (see CLAUDE.md).
        .package(url: "https://github.com/automerge/automerge-swift", revision: "72d288c81f7f93fffc77910a8ad8b92884afd1f2"),
    ],
    targets: [
        // The note model, parsers and engines, with nothing but Foundation, to share with an iOS app.
        .target(name: "SticklerCore", swiftSettings: settings),
        // The note ↔ Automerge document mapping for Stickler Server (format/SyncFormat.md).
        .target(name: "SticklerSync", dependencies: ["SticklerCore", .product(name: "Automerge", package: "automerge-swift")], swiftSettings: settings),
        .target(name: "SticklerKit", dependencies: ["SticklerCore"], swiftSettings: settings),
        .executableTarget(name: "Stickler", dependencies: ["SticklerKit"], swiftSettings: settings),
        // Editor and storage checks: `swift run SticklerChecks`
        .executableTarget(name: "SticklerChecks", dependencies: ["SticklerCore", "SticklerKit", "SticklerSync"], swiftSettings: settings),
    ]
)

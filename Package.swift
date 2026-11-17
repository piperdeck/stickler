// swift-tools-version: 6.0
import PackageDescription

let settings: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Stickler",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SticklerKit", swiftSettings: settings),
        .executableTarget(name: "Stickler", dependencies: ["SticklerKit"], swiftSettings: settings),
        // The "Sticky Note" desktop widgets, packaged as an app extension by scripts/build.sh.
        .executableTarget(name: "SticklerWidget",
                          swiftSettings: settings + [.unsafeFlags(["-application-extension"])],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension"]),
                                           .linkedFramework("WidgetKit"), .linkedFramework("SwiftUI")]),
        // Editor and storage checks: `swift run SticklerChecks`
        .executableTarget(name: "SticklerChecks", dependencies: ["SticklerKit"], swiftSettings: settings),
    ]
)

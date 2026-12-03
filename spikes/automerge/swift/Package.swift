// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Spike",
    platforms: [.macOS(.v14)],
    dependencies: [
        // 0.7.2 plus Cursor(bytes:) (spec Q29), until that's released upstream: .swiftpm/configuration/mirrors.json
        // sends this URL to our fork (github.com/piperdeck/automerge-swift), for automerge-repo-swift's use of it too.
        .package(url: "https://github.com/automerge/automerge-swift", revision: "72d288c81f7f93fffc77910a8ad8b92884afd1f2"),
        .package(url: "https://github.com/automerge/automerge-repo-swift", exact: "0.3.2"),
    ],
    targets: [
        .executableTarget(name: "spike", dependencies: [
            .product(name: "Automerge", package: "automerge-swift"),
            .product(name: "AutomergeRepo", package: "automerge-repo-swift"),
        ], linkerSettings: [
            // automerge-repo-swift's logger force-unwraps Bundle.main.bundleIdentifier, which a bare tool lacks.
            .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker", "Info.plist"]),
        ]),
    ]
)

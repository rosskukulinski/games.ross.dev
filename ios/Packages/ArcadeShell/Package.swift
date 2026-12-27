// swift-tools-version: 6.0
import PackageDescription

// Everything about the app that can be tested without a device: serving the
// bundled site, proxying the leaderboard API, and reading the build's expiry.
// Builds and tests on macOS with only the Xcode Command Line Tools.
let package = Package(
    name: "ArcadeShell",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ArcadeShell", targets: ["ArcadeShell"])
    ],
    targets: [
        .target(name: "ArcadeShell"),
        .testTarget(name: "ArcadeShellTests", dependencies: ["ArcadeShell"]),
    ]
)

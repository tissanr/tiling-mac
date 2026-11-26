// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TilingMac",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TilingLayout"),
        .executableTarget(name: "TilingMac", dependencies: ["TilingLayout"]),
        .testTarget(name: "TilingLayoutTests", dependencies: ["TilingLayout"]),
        .testTarget(name: "TilingMacTests", dependencies: ["TilingMac"]),
    ]
)

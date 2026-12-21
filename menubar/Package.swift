// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeOrqBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ClaudeOrqBar", path: "Sources")
    ]
)

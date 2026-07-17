// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GhosttyManager",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "GhosttyManager",
            path: "Sources/GhosttyManager",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "soundcheck",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "soundcheck",
            path: "Sources/soundcheck"
        )
    ]
)

// swift-tools-version: 5.9
// GrooveCore: the shared Swift core (no UI). Used by the Mac lab app now and the iPhone app later.
import PackageDescription

let package = Package(
    name: "GrooveCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "GrooveCore", targets: ["GrooveCore"])
    ],
    targets: [
        .target(name: "GrooveCore", path: "Sources/GrooveCore"),
        .testTarget(name: "GrooveCoreTests", dependencies: ["GrooveCore"], path: "Tests/GrooveCoreTests"),
    ]
)

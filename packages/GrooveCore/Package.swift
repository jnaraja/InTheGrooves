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
        // AprilTag C library v3.4.5 (AprilRobotics/apriltag), BSD 2-Clause, vendored: only what tag36h11 needs.
        // Approved by Jonathan 2026-12-20. License: Sources/CAprilTag/LICENSE.md.
        .target(
            name: "CAprilTag",
            path: "Sources/CAprilTag",
            exclude: ["LICENSE.md"],
            cSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("include/common"),
            ]
        ),
        // Courses/*.json: putting courses as data (course mode, 2026-12-28).
        .target(name: "GrooveCore", dependencies: ["CAprilTag"], path: "Sources/GrooveCore",
                resources: [.process("Courses")]),
        .testTarget(name: "GrooveCoreTests", dependencies: ["GrooveCore"], path: "Tests/GrooveCoreTests"),
    ]
)

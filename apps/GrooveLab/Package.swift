// swift-tools-version: 5.9
// Groove Lab: the Mac lab app. Milestone 1B: live camera preview and clip recording.
// A thin SwiftUI window; camera and recording logic live in GrooveCore.
import PackageDescription

let package = Package(
    name: "GrooveLab",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(path: "../../packages/GrooveCore")
    ],
    targets: [
        .executableTarget(
            name: "GrooveLab",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/GrooveLab"
        ),
        // Headless check: record N seconds from a camera through GrooveCore and print the clip summary.
        .executableTarget(
            name: "grooverec-check",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/grooverec-check"
        ),
        // Parity check: runs the Swift ball finder on a recorded clip and compares it with the Python reference.
        .executableTarget(
            name: "ballfinder-check",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/ballfinder-check"
        ),
        // Parity check: Swift AprilTag detection on a raw gray frame, compared with the Python lab (cardcal.detect_tags).
        .executableTarget(
            name: "tag-check",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/tag-check"
        ),
        // Parity check: the Swift mat calibration (from a card clip, or from stops exported by Python).
        .executableTarget(
            name: "matcal-swift",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/matcal-swift"
        ),
        // Parity check: steady frame times in Swift (whole clip, or live with only a short look ahead).
        .executableTarget(
            name: "frametiming-check",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/frametiming-check"
        ),
        // Parity check: Swift putt timing on a recorded clip (full search, or the live following window).
        .executableTarget(
            name: "putt-check",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/putt-check"
        ),
        // Live putt readout fed from a recorded clip (checks the live path without the camera).
        .executableTarget(
            name: "live-sim",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "Sources/live-sim"
        ),
    ]
)

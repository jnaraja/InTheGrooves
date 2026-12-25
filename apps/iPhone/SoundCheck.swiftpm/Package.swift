// swift-tools-version: 5.9
// Sound Check for iPhone (Milestone 8): the iPhone's own back camera, not the Mac webcam path.
// Lists the real formats per lens, records test clips in Groove Lab's format (.mov + .frames.csv + .json),
// reports delivered fps and missed frames. Open this folder in Xcode, pick your iPhone, press Run.
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Sound Check",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "Sound Check",
            targets: ["AppModule"],
            bundleIdentifier: "io.inthegrooves.soundcheck",
            teamIdentifier: "",
            displayVersion: "0.1",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .camera),
            accentColor: .presetColor(.green),
            supportedDeviceFamilies: [.phone],
            supportedInterfaceOrientations: [.landscapeRight, .landscapeLeft],
            capabilities: [
                .camera(purposeString: "Sound Check records test clips from the back camera to measure frame rate.")
            ]
        )
    ],
    dependencies: [
        .package(path: "../../../packages/GrooveCore")
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            dependencies: [.product(name: "GrooveCore", package: "GrooveCore")],
            path: "."
        )
    ]
)

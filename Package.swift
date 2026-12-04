// swift-tools-version: 6.0
// Dipakai oleh xtool (build lokal di Linux/WSL). CI tetap memakai project.yml (XcodeGen).
import PackageDescription

let package = Package(
    name: "HRBridge",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        // xtool: tepat satu library product = app utama.
        .library(name: "HRBridge", targets: ["HRBridge"]),
    ],
    targets: [
        .target(
            name: "HRBridge",
            path: "Sources",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "HRBridgeTests",
            dependencies: ["HRBridge"],
            path: "Tests",
            exclude: ["Info.plist"]
        ),
    ],
    swiftLanguageModes: [.v5]
)

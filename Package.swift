// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FXHub",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "FXCore"),
        .executableTarget(name: "FXHub", dependencies: ["FXCore"]),
        .testTarget(name: "FXCoreTests", dependencies: ["FXCore"]),
    ],
    swiftLanguageModes: [.v5]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FXHub",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "FXCore"),
        .executableTarget(name: "FXHub", dependencies: ["FXCore"]),
        .testTarget(name: "FXCoreTests", dependencies: ["FXCore"]),
    ],
    swiftLanguageVersions: [.v5]
)

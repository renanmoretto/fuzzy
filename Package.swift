// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FXHub",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "FuzzyCore"),
        .executableTarget(name: "FXHub", dependencies: ["FuzzyCore"]),
        .testTarget(name: "FuzzyCoreTests", dependencies: ["FuzzyCore"]),
    ],
    swiftLanguageModes: [.v5]
)

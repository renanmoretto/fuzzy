// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Fuzzy",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "FuzzyCore"),
        .executableTarget(name: "Fuzzy", dependencies: ["FuzzyCore"]),
        .testTarget(name: "FuzzyCoreTests", dependencies: ["FuzzyCore"]),
    ],
    swiftLanguageModes: [.v5]
)

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "RideCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "RideCore", targets: ["RideCore"]),
    ],
    targets: [
        .target(name: "RideCore"),
        .testTarget(name: "RideCoreTests", dependencies: ["RideCore"]),
    ],
    swiftLanguageModes: [.v6]
)

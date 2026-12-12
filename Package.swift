// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SnappyStorage",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
        .tvOS(.v16),
        .watchOS(.v9),
        .visionOS(.v1)
    ],
    products: [
        .library(name: "SnappyStorage", targets: ["SnappyStorage"])
    ],
    targets: [
        .target(name: "SnappyStorage"),
        .testTarget(name: "SnappyStorageTests", dependencies: ["SnappyStorage"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac-click-through",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClickThroughCore", targets: ["ClickThroughCore"]),
        .library(name: "ClickThroughEngine", targets: ["ClickThroughEngine"]),
    ],
    targets: [
        .target(name: "ClickThroughCore"),
        .target(name: "ClickThroughEngine", dependencies: ["ClickThroughCore"]),
        .testTarget(name: "ClickThroughCoreTests", dependencies: ["ClickThroughCore"]),
    ]
)
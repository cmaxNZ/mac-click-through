// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac-click-through",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClickThroughCore", targets: ["ClickThroughCore"]),
    ],
    targets: [
        .target(name: "ClickThroughCore"),
        .testTarget(name: "ClickThroughCoreTests", dependencies: ["ClickThroughCore"]),
    ]
)
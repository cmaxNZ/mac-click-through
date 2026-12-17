// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "mac-click-through",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClickThroughCore", targets: ["ClickThroughCore"]),
        .library(name: "ClickThroughEngine", targets: ["ClickThroughEngine"]),
        .executable(name: "mac-click-through", targets: ["ClickThroughApp"]),
    ],
    targets: [
        .target(name: "ClickThroughCore"),
        .target(name: "ClickThroughEngine", dependencies: ["ClickThroughCore"]),
        .executableTarget(
            name: "ClickThroughApp",
            dependencies: ["ClickThroughCore", "ClickThroughEngine"],
            // Linux builds skip SwiftUI; the app target only compiles on macOS.
            swiftSettings: [.define("MAC_CLICK_THROUGH_APP")]
        ),
        .testTarget(name: "ClickThroughCoreTests", dependencies: ["ClickThroughCore"]),
    ]
)
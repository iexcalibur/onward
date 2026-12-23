// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Onward",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "OnwardKit"),
        .executableTarget(name: "Onward", dependencies: ["OnwardKit"]),
        .executableTarget(name: "onward-mcp", dependencies: ["OnwardKit"], path: "Sources/OnwardMCP"),
        .testTarget(name: "OnwardKitTests", dependencies: ["OnwardKit"]),
    ],
    swiftLanguageModes: [.v5]
)

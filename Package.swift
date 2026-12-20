// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LordMouse",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LordMouseCore"),
        .executableTarget(name: "LordMouse", dependencies: ["LordMouseCore"]),
        .executableTarget(name: "lordmouse-cli", dependencies: ["LordMouseCore"], path: "Sources/LordMouseCLI"),
        .executableTarget(name: "lordmouse-mcp", dependencies: ["LordMouseCore"], path: "Sources/LordMouseMCP"),
        .testTarget(name: "LordMouseCoreTests", dependencies: ["LordMouseCore"]),
    ],
    swiftLanguageModes: [.v5]
)

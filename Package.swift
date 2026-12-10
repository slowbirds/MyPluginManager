// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "MyPluginManager",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MyPluginManager", resources: [.process("Resources")]),
        .testTarget(name: "MyPluginManagerTests", dependencies: ["MyPluginManager"])
    ]
)

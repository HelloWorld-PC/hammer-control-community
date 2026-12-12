// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HammerMenu",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "HammerMenu", targets: ["HammerMenu"]),
    ],
    targets: [
        .target(
            name: "HammerMenuCore",
            path: "Sources/HammerMenuCore"
        ),
        .executableTarget(
            name: "HammerMenu",
            dependencies: ["HammerMenuCore"],
            path: "Sources/HammerMenu"
        ),
        .testTarget(
            name: "HammerMenuCoreTests",
            dependencies: ["HammerMenuCore"],
            path: "Tests/HammerMenuCoreTests"
        ),
    ]
)

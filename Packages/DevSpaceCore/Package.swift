// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DevSpaceCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DevSpaceCore", targets: ["DevSpaceCore"]),
    ],
    targets: [
        .target(name: "DevSpaceCore"),
        .testTarget(
            name: "DevSpaceCoreTests",
            dependencies: ["DevSpaceCore"]
        ),
    ]
)

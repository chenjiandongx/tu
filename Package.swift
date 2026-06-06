// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "tu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "tu"
        ),
        .testTarget(
            name: "tuTests",
            dependencies: ["tu"]
        ),
    ]
)

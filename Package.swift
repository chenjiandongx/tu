// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "tu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "tu",
            resources: [
                .copy("Resources/Icons"),
                .copy("Resources/ModelNameRules.json"),
                .copy("Resources/Pricing.json"),
                .copy("Resources/PricingAliases.json")
            ]
        ),
        .testTarget(
            name: "tuTests",
            dependencies: ["tu"]
        )
    ]
)

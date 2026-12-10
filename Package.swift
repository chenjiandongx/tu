// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "tu",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/facebook/zstd.git", exact: "1.5.7")
    ],
    targets: [
        .executableTarget(
            name: "tu",
            dependencies: [.product(name: "libzstd", package: "zstd")],
            resources: [
                .copy("Resources/Icons"),
                .copy("Resources/ModelNameRules.json"),
                .copy("Resources/Pricing.json"),
                .copy("Resources/PricingAliases.json"),
                .copy("Resources/PricingVariants.json")
            ]
        ),
        .testTarget(
            name: "tuTests",
            dependencies: ["tu"]
        )
    ]
)

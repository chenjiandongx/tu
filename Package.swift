// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "tu",
    platforms: [.macOS(.v14)],
    targets: [
        // Vendored zstd decompressor (facebook/zstd v1.5.7 single-file decoder,
        // decode-only) for dsh's session.v4.jsonl.zstd logs. macOS ships no
        // zstd and the Compression framework has no ZSTD algorithm.
        .target(
            name: "Czstd",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "tu",
            dependencies: ["Czstd"],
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

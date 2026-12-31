// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PluginDatabasePreview",
    defaultLocalization: "en",
    platforms: [.macOS("14.0"), .iOS(.v17)],
    products: [
        .library(name: "PluginDatabasePreview", targets: ["PluginDatabasePreview"]),
    ],
    dependencies: [
        .package(url: "https://github.com/lumi-softworks/LumiKernel.git", from: "1.1.1"),
        .package(url: "https://github.com/lumi-softworks/LumiLocalization.git", from: "1.0.2"),
        .package(path: "../ProviderEditor"),
        .package(path: "../KitDatabaseViewer"),
    ],
    targets: [
        .target(
            name: "PluginDatabasePreview",
            dependencies: [
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "LumiLocalizationKit", package: "LumiLocalization"),
                .product(name: "ProviderEditor", package: "ProviderEditor"),
                "KitDatabaseViewer",
            ],
            path: "Sources/PluginDatabasePreview",
            resources: [.process("../../Resources/Localizable.xcstrings")]
        ),
        .testTarget(
            name: "PluginDatabasePreviewTests",
            dependencies: [
                "PluginDatabasePreview",
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderEditor", package: "ProviderEditor"),
                "KitDatabaseViewer",
            ],
            path: "Tests"
        ),
    ]
)

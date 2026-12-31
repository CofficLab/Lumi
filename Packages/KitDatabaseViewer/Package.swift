// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KitDatabaseViewer",
    defaultLocalization: "en",
    platforms: [.macOS("14.0"), .iOS(.v17)],
    products: [
        .library(name: "KitDatabaseViewer", targets: ["KitDatabaseViewer"]),
    ],
    dependencies: [
        .package(url: "https://github.com/lumi-softworks/LumiLocalization.git", from: "1.0.2"),
    ],
    targets: [
        .target(
            name: "KitDatabaseViewer",
            dependencies: [
                .product(name: "LumiLocalizationKit", package: "LumiLocalization"),
            ],
            path: "Sources/KitDatabaseViewer",
            resources: [.process("../../Resources/Localizable.xcstrings")]
        ),
        .testTarget(
            name: "KitDatabaseViewerTests",
            dependencies: [
                "KitDatabaseViewer",
                .product(name: "LumiLocalizationKit", package: "LumiLocalization"),
            ],
            path: "Tests"
        ),
    ]
)

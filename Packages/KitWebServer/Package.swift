// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KitWebServer",
    defaultLocalization: "en",
    platforms: [
        .macOS("14.0"),
        .iOS(.v17)
    ],
    products: [
        .library(name: "KitWebServer", targets: ["KitWebServer"])
    ],
    dependencies: [
        .package(name: "ProviderWebServer", path: "../ProviderWebServer"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.28.1"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.13.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.105.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.8.0"),
    ],
    targets: [
        .target(
            name: "KitWebServer",
            dependencies: [
                .product(name: "ProviderWebServer", package: "ProviderWebServer"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            path: "Sources/KitWebServer"
        ),
        .testTarget(
            name: "KitWebServerTests",
            dependencies: ["KitWebServer"],
            path: "Tests/KitWebServerTests"
        )
    ]
)

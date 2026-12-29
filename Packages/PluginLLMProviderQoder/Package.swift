// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PluginLLMProviderQoder",
    platforms: [
        .macOS("14.0"),
        .iOS(.v17)
    ],
    products: [
        .library(name: "PluginLLMProviderQoder", targets: ["PluginLLMProviderQoder"]),
    ],
    dependencies: [
        .package(url: "https://github.com/lumi-softworks/LumiKernel.git", from: "1.1.1"),
        .package(url: "https://github.com/lumi-softworks/LumiProviderLLMManager.git", from: "1.0.0"),
        .package(url: "https://github.com/lumi-softworks/LumiKitLLM.git", from: "1.0.1"),
        .package(url: "https://github.com/lumi-softworks/LumiLogging.git", from: "1.0.2"),
        .package(url: "https://github.com/lumi-softworks/LumiProviders.git", from: "1.26.0"),
    ],
    targets: [
        .target(
            name: "PluginLLMProviderQoder",
            dependencies: [
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderLLMManager", package: "LumiProviderLLMManager"),
                .product(name: "KitLLM", package: "LumiKitLLM"),
                .product(name: "LumiLoggingKit", package: "LumiLogging"),
                .product(name: "ProviderProject", package: "LumiProviders"),
                .product(name: "ProviderChatSection", package: "LumiProviders"),
                .product(name: "ProviderConversation", package: "LumiProviders"),
            ],
            path: "Sources/PluginLLMProviderQoder"
        ),
        .testTarget(
            name: "PluginLLMProviderQoderTests",
            dependencies: [
                "PluginLLMProviderQoder",
                .product(name: "KernelCore", package: "LumiKernel"),
                .product(name: "ProviderLLMManager", package: "LumiProviderLLMManager"),
                .product(name: "KitLLM", package: "LumiKitLLM"),
                .product(name: "ProviderChatSection", package: "LumiProviders"),
            ],
            path: "Tests/PluginLLMProviderQoderTests"
        ),
    ]
)

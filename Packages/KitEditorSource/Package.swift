// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "KitEditorSource",
    platforms: [.macOS("14.0"), .iOS(.v17)],
    products: [
        .library(
            name: "EditorSource",
            targets: ["EditorSource"]
        )
    ],
    dependencies: [
        .package(
            path: "../KitEditorTextView"
        ),
        .package(path: "../KitEditorLanguageRuntime"),
        .package(url: "https://github.com/lumi-softworks/LumiLocalization.git", from: "1.0.2"),
        .package(url: "https://github.com/ChimeHQ/SwiftTreeSitter.git", from: "0.25.0"),
        .package(url: "https://github.com/ChimeHQ/TextStory", from: "0.9.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter", from: "0.25.10"),
        .package(url: "https://github.com/apple/swift-collections.git", .upToNextMajor(from: "1.7.6")),
        // 本地化的 TextFormation 0.9.0：补了上游缺失的 Rearrange 直接依赖，
        // 否则测试目标的动态 product 链接不到 NSRange 扩展符号。
        .package(path: "../TextFormation")
    ],
    targets: [
        .target(
            name: "EditorSource",
            dependencies: [
                .product(name: "EditorTextView", package: "KitEditorTextView"),
                .product(name: "EditorLanguageRuntime", package: "KitEditorLanguageRuntime"),
                .product(name: "TextFormation", package: "TextFormation"),
                .product(name: "EditorTextViewObjC", package: "KitEditorTextView"),
                .product(name: "LumiLocalizationKit", package: "LumiLocalization"),
                .product(name: "SwiftTreeSitter", package: "SwiftTreeSitter"),
                .product(name: "TextStory", package: "TextStory"),
                .product(name: "TreeSitter", package: "tree-sitter"),
                .product(name: "_RopeModule", package: "swift-collections"),
            ],
            path: "Sources/KitEditorSource",
            resources: [
                .process("EditorSource/Symbols.xcassets")
            ]
        ),
        .testTarget(
            name: "EditorSourceTests",
            dependencies: ["EditorSource"],
            path: "Tests"
        ),
    ]
)

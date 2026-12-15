// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "KitEditorTextView",
    defaultLocalization: "en",
    platforms: [.macOS("14.0"), .iOS(.v17)],
    products: [
        // A Fast, Efficient text view for code.
        .library(
            name: "EditorTextView",
            targets: ["EditorTextView"]
        ),
        // ObjC 附加层：KitEditorSource 的 GutterView 直接用它的类型，
        // 之前只能靠 EditorTextView 传递可见，动态链接时符号找不到。
        .library(
            name: "EditorTextViewObjC",
            targets: ["EditorTextViewObjC"]
        ),
    ],
    dependencies: [
        // Text mutation, storage helpers
        .package(
            url: "https://github.com/ChimeHQ/TextStory",
            from: "0.9.2"
        ),
        // Useful data structures
        .package(
            url: "https://github.com/apple/swift-collections.git",
            .upToNextMajor(from: "1.7.6")
        ),
        // Logging protocol
        .package(url: "https://github.com/lumi-softworks/LumiLogging.git", from: "1.0.2"),
        // Runtime localization
        .package(url: "https://github.com/lumi-softworks/LumiLocalization.git", from: "1.0.2"),
    ],
    targets: [
        // The main text view target.
        .target(
            name: "EditorTextView",
            dependencies: [
                "TextStory",
                .product(name: "Collections", package: "swift-collections"),
                .product(name: "DequeModule", package: "swift-collections"),
                "EditorTextViewObjC",
                .product(name: "LumiLoggingKit", package: "LumiLogging"),
                .product(name: "LumiLocalizationKit", package: "LumiLocalization"),
            ],
            path: ".",
            exclude: ["Sources/EditorTextViewObjC"],
            sources: ["Sources"],
            resources: [
                .process("Resources")
            ]
        ),

        // ObjC addons
        .target(
            name: "EditorTextViewObjC",
            publicHeadersPath: "include"
        ),
        .testTarget(
            name: "EditorTextViewTests",
            dependencies: [
                "EditorTextView",
            ],
            path: "Tests"
        ),
    ]
)

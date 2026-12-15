// swift-tools-version: 5.8
//
// 本地化自 ChimeHQ/TextFormation 0.9.0（BSD 3-Clause，见 LICENSE）。
//
// 与上游唯一的差异：target 补上对 `Rearrange` 的直接依赖。上游 0.9.0 只声明了
// `TextStory`，但源码用了 Rearrange 的 `NSRange` 扩展（`range.max` / `NSRange.zero`）。
// 静态链接时这些符号被最终二进制的合并对象掩盖；Xcode 为测试目标构建动态 product
// 时只按声明的依赖链接，符号就找不到了（上游 main 已修，但未发版）。

import PackageDescription

let package = Package(
    name: "TextFormation",
    platforms: [
		.macOS(.v10_15),
		.macCatalyst(.v13),
		.iOS(.v13),
		.tvOS(.v13),
	],
    products: [
        .library(name: "TextFormation", targets: ["TextFormation"]),
    ],
    dependencies: [
		.package(url: "https://github.com/ChimeHQ/TextStory", from: "0.9.0"),
		.package(url: "https://github.com/ChimeHQ/Rearrange", from: "2.1.1"),
    ],
    targets: [
        .target(name: "TextFormation", dependencies: ["TextStory", "Rearrange"]),
        .testTarget(name: "TextFormationTests", dependencies: ["TextFormation"]),
    ]
)

let swiftSettings: [SwiftSetting] = [
	.enableExperimentalFeature("StrictConcurrency")
]

for target in package.targets {
	var settings = target.swiftSettings ?? []
	settings.append(contentsOf: swiftSettings)
	target.swiftSettings = settings
}

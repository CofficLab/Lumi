# KitProjectDetect

Lumi 的项目类型识别 Kit 包：只看项目根目录的清单文件，推断出「这是个什么项目」，
输出同时给人看（类型名）和给 UI 看（SF Symbol 图标）的描述。

- 判定规则表集中在 `ProjectTypeDetector` 一处，agent 工具与聊天空态共用同一份结果。
- 提供纯函数版本，判定逻辑可单测覆盖，不必造临时目录。

## Package

- Product: `KitProjectDetect`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `ProjectTypeDetector` | 项目类型推断：`detect(at root: URL)`、`detect(rootEntryNames: [String])`、`detect(rootEntryNames: Set<String>)` |
| `ProjectTypeDescriptor` | 推断结果：`labels`（展示名列表）、`symbolName`（SF Symbol）、`isUnknown`、`displayText`、`unknown` |

### 判定规则

规则表按优先级排列，多个类型可同时命中（`labels` 顺序即优先级）：

| 清单文件 / 后缀 | 展示名 | 图标 |
| --- | --- | --- |
| `Package.swift` | Swift (Xcode / SPM) | `swift` |
| `*.xcodeproj` | Xcode | `hammer` |
| `package.json` | Node / JavaScript | `cube.box` |
| `Cargo.toml` | Rust | `gearshape.2` |
| `pyproject.toml`、`requirements.txt` | Python | `chevron.left.forwardslash.chevron.right` |
| `go.mod` | Go | `shippingbox` |
| `Gemfile` | Ruby | `diamond` |
| `build.gradle`、`build.gradle.kts`、`pom.xml` | Java / Kotlin | `cup.and.saucer` |
| `*.sln`、`*.csproj` | C# / .NET | `number` |
| `composer.json` | PHP | `elephant` |
| `pubspec.yaml` | Dart / Flutter | `bird` |
| `mix.exs` | Elixir | `drop` |
| `build.sbt` | Scala | `square.stack.3d.up` |
| `stack.yaml`、`*.cabal` | Haskell | `function` |
| `build.zig` | Zig | `zap` |
| `DESCRIPTION` | R | `chart.bar` |

### 行为要点

- **只看根目录**：清单文件一律位于项目根目录，一次 `contentsOfDirectory` 即可覆盖全部常见工程形态；
  刻意不递归，避免把「打开一个项目」的成本从一次 stat 变成一次全树遍历。
- **不抛错**：目录不可读时返回 `.unknown`，因为调用方多半在渲染一条提示信息，
  抛异常反而会让整块 UI 消失。
- `.xcodeproj` 只作为「Xcode 工程容器」证据，不直接判定为 Swift——工程里可能只有 Obj-C / C / C++。
- 无法识别时 `symbolName` 为 `folder`，`labels` 为空，`displayText` 为 `nil`。

### 目录结构

```
Sources/KitProjectDetect/
├── ProjectTypeDescriptor.swift  # 结果模型
└── ProjectTypeDetector.swift     # 规则表与推断实现
```

## 依赖与集成

本包零依赖，只使用 Foundation。

```swift
dependencies: [
    .package(path: "../KitProjectDetect"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitProjectDetect"]),
]
```

### 使用示例

```swift
import KitProjectDetect

// 磁盘版本
let descriptor = ProjectTypeDetector.detect(at: projectRootURL)
if let text = descriptor.displayText {
    print("项目类型：\(text)")     // 例如 "Swift (Xcode / SPM); Xcode"
}
print(descriptor.symbolName)        // 供 SwiftUI 用作图标名

// 纯函数版本（便于单测）
let unit = ProjectTypeDetector.detect(rootEntryNames: ["Package.swift", "main.xcodeproj"])
print(unit.labels)                  // ["Swift (Xcode / SPM)", "Xcode"]
```

## Testing

From this package directory:

```sh
swift test
```

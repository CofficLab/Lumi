# KitTestSupport

Lumi 的测试隔离 Kit 包：提供临时目录、隔离的 `UserDefaults`、临时存储 Provider，
以及「测试进程判定 + 目录守卫」，让各包测试不会读写开发者本机的真实数据目录。

- 本仓库中的 `Package.swift` 是一个**测试壳**：实现已迁移到远程仓库
  `lumi-softworks/LumiKitTestSupport`，这里从远程 product 导入，避免与远程同名 target 冲突。
- 远程包把能力切成两个 target：`KitTestIsolation`（可进生产包，被插件生产代码引用）与
  `KitTestSupport`（只被 testTarget 引用）。

## Package

- Product: 本包只声明测试 target，不产出 library product；实际 library 由远程包
  `LumiKitTestSupport` 提供（`KitTestSupport` / `KitTestIsolation` 两个 product）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `TestProcessDetector` | 判断当前进程是否跑单元测试：`isTestProcess` |
| `IsolatedDirectoryGuard` | 目录守卫：`resolve(injected:owner:accessor:fallback:)` → `Outcome`（`.resolved` / `.refused`）、`directory(...)`（拒绝时 `fatalError`）、`refusalMessage(owner:accessor:)` |
| `IsolatedUserDefaults` | 隔离的偏好实例：`make(prefix:)`、`defaults`、`suiteName`、`string(forKey:)`、`set(_:forKey:)`、`remove(forKey:)`、`reset()` |
| `TemporaryDirectory` | 临时目录：`init(prefix:)`、`make(_:)`、`url`、`appending(_:isDirectory:)`、`remove()`；错误类型 `TemporaryDirectoryError` |
| `TemporaryStorageProvider` | 临时存储 Provider（实现 `StorageProviding`）：`make(prefix:)`、`dataRootDirectory`、`dataRootDirectoryName`、`pluginDataDirectory(for:)`、`coreDataDirectory()`、`cleanup()` |

### 行为要点

- **不用 `NSClassFromString("XCTestCase")` 判定测试进程**：它在两种运行方式下都为 true，
  却无法区分「测试进程」与「为了承载 UI 测试而链接了 XCTest 的 Debug App」——
  后者误判会让正式 App 进程把数据写进临时目录，掩盖真实缺陷。
- 判据覆盖 `xcodebuild test`（主 bundle 为 `.xctest` 且注入 `XCTestConfigurationFilePath`）
  与 `swift test`（可执行文件为 `xctest` / `swiftpm-testing-helper`）。
- **拒绝时崩溃而非静默降级**：`IsolatedDirectoryGuard.directory(...)` 在测试进程里
  遇到「未注入运行时目录」时直接 `fatalError`；需要不崩溃地验证契约时用 `resolve(...)`。
- 拒绝信息包含归属者类型名与访问入口符号名，并给出「用临时目录注入」的修复示例。
- `TemporaryStorageProvider` 的数据根落在临时目录内，目录名带版本号（`db_debug_v6`），
  插件目录与核心目录按需创建，`cleanup()` 一次性删除整个临时根。
- `IsolatedUserDefaults` 使用独立 suite，实例之间互不可见，也不会影响 `UserDefaults.standard`。

### 目录结构

```
Sources/
├── KitTestIsolation/
│   ├── TestProcessDetector.swift   # 测试进程判定
│   └── IsolatedDirectoryGuard.swift # 目录守卫
└── KitTestSupport/
    ├── IsolatedUserDefaults.swift   # 隔离偏好
    ├── TemporaryDirectory.swift     # 临时目录
    └── TemporaryStorageProvider.swift # 临时存储 Provider
```

## 依赖与集成

- 远程 `LumiKitTestSupport` → `KitTestSupport` / `KitTestIsolation`。
- 远程 `LumiKitTestSupport` 内部依赖 `LumiProviders` → `ProviderStorage`（`StorageProviding` 协议）。

```swift
dependencies: [
    .package(path: "../KitTestSupport"),
],
targets: [
    .testTarget(
        name: "YourPackageTests",
        dependencies: [
            .product(name: "KitTestSupport", package: "LumiKitTestSupport"),
            .product(name: "KitTestIsolation", package: "LumiKitTestSupport"),
        ]
    ),
]
```

### 使用示例

```swift
import Testing
import KitTestSupport
import KitTestIsolation

@Test
func writesOnlyIntoTemporaryDirectory() throws {
    // 1) 注入临时目录，避免测试触碰真实数据目录
    let directory = try TemporaryDirectory(prefix: "my-plugin")
    defer { directory.remove() }
    MyRuntime.configure(settingsDirectory: directory.appending("settings"))

    // 2) 隔离的 UserDefaults
    let defaults = IsolatedUserDefaults.make(prefix: "my-plugin")
    defaults.set("value", forKey: "key")
    #expect(defaults.string(forKey: "key") == "value")
    defaults.reset()

    // 3) 断言确实在测试进程里
    #expect(TestProcessDetector.isTestProcess)
}
```

## Testing

From this package directory:

```sh
swift test
```

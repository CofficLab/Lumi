# KitKeychain

Lumi 的系统 Keychain 存储 Kit 包：把「读 / 写 / 删」这类钥匙串操作收敛到一处，
并区分「条目不存在」与「钥匙串不可用」两类失败，避免上层把临时故障误判成「用户还没配密码」。

- 后端抽象：`KeychainBackend` 协议 + `SystemKeychainBackend` 系统实现，
  测试可注入内存假实现。
- 失败分类：`KeychainStatus`（found / missing / transientFailure / unexpected）
  与 `KeychainStoreError`（带 OSStatus 的 `LocalizedError`）。
- 无交互读取：后台 / headless 路径可关闭系统授权弹窗，避免读取阻塞在无人应答的对话框上。
- 瞬时失败自动重试：最多 4 次，指数退避 50ms → 100ms → 200ms。

## Package

- Product: `KitKeychain`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `KeychainBackend` | 钥匙串后端协议：`read(service:account:allowInteraction:)` / `write` / `delete` |
| `SystemKeychainBackend` | 基于 Security 框架 `SecItem*` 的系统实现，串行队列上执行 |
| `KeychainResult` | 后端原始结果（`OSStatus` + 可选 `Data`） |
| `KeychainStatus` | 结果分类：`.found(Data)` / `.missing` / `.transientFailure` / `.unexpected` |
| `KeychainStoreError` | 存储层错误：`readFailed` / `writeFailed` / `deleteFailed` / `missingDataForSuccessfulRead` / `invalidStringData` |
| `KeychainStore` | 面向业务的字符串存储门面，封装重试、迁移与错误语义 |
| `classifyKeychainResult(status:data:)` | 把 `OSStatus` 归类为 `KeychainStatus` 的自由函数 |
| `KeychainError` | `KeychainStatus` 的类型别名（便于旧调用点继续使用） |

### 行为要点

- `SystemKeychainBackend` 全部走专用 GCD 串行队列：`SecItemCopyMatching_osx` 在
  Swift 协作线程池上会触发 `EXC_BREAKPOINT`，统一串行化规避。
- `allowInteraction: false` 时使用 `kSecUseAuthenticationUIFail`：
  需要授权的条目直接返回 `errSecInteractionNotAllowed`，而不是弹出系统密码框。
- 写入先 `SecItemUpdate` 后 `SecItemAdd`，条目可访问性为 `kSecAttrAccessibleWhenUnlocked`。
- `KeychainStore.setReportingErrors` 按字节原样存储，不裁剪空白、不先删后写；
  只有传入真正的空字符串 `""` 才删除条目。
- `loadMigratingLegacyUserDefaults…` 先读钥匙串，没有则从 legacy `UserDefaults` 读取并
  **在写入成功之后**删除旧值，避免瞬时失败丢失唯一副本。
- legacy 偏好域默认是 `UserDefaults.standard`；测试必须注入隔离实例
  （`KitTestSupport.IsolatedUserDefaults`）。

### 目录结构

```
Sources/KitKeychain/
├── KeychainBackend.swift   # KeychainBackend 协议、KeychainResult、SystemKeychainBackend
├── KeychainError.swift     # KeychainStatus、KeychainStoreError、classifyKeychainResult
├── KeychainStore.swift     # KeychainStore：读取/写入/删除/迁移 + 瞬时重试
└── KitKeychain.swift       # KeychainError 类型别名
```

## 依赖与集成

本包零依赖（只依赖系统 Security / Foundation 框架）。

```swift
dependencies: [
    .package(path: "../KitKeychain"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitKeychain"]),
]
```

### 使用示例

```swift
import KitKeychain

let store = KeychainStore(service: "com.lumi.api-keys")

// 写入（失败时抛 KeychainStoreError）
try store.setReportingErrors("sk-123456", forKey: "openai")

// 读取：nil 只表示「没有这一项」，其它故障会抛错
if let key = try store.stringReportingErrors(forKey: "openai") {
    print("found: \(key)")
}

// 后台 / headless 路径：禁止弹出系统授权 UI
let headless = try store.stringWithoutPromptReportingErrors(forKey: "openai")

// 区分「未配置」与「钥匙串不可用」
switch classifyKeychainResult(status: errSecItemNotFound, data: nil) {
case .missing: print("not configured")
case .transientFailure, .unexpected: print("keychain unavailable")
case .found: break
}
```

## Testing

From this package directory:

```sh
swift test
```

# PluginMail

IMAP / SMTP 邮件客户端：多账户、三栏工作区、撰写发送，并提供 Agent 工具。

底层 IMAP / SMTP 协议实现由 `KitMail` 承担，本包只负责账户 UI 与 Agent 工具接入。

## Package

- Product: `PluginMail`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`MailPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.mail"` |
| `order` | `120` |
| `metadata` | `category: .system`、`stage: .preview`、`policy: .disabledByDefault` |
| `onBoot(kernel:)` | 解析 `StorageProviding` 得到插件数据目录，装配账户存储 / 偏好存储 / 缓存，注册「邮件账户」设置入口与 ActivityBar 入口 |
| `onEnable` / `onDisable` / `onShutdown` | 运行时启停与退出清理（`onShutdown` 断开全部会话并回收入口） |

插件持有的服务（均为 `lazy`，数据目录在 `onBoot` 时才确定）：

| 属性 | 说明 |
|------|------|
| `accountStore` | `MailAccountStore`——账户配置与密码 |
| `localStore` | `MailPluginLocalStore`——UI 级偏好 |
| `cacheService` | `MailCacheService`——本地缓存（SwiftData） |
| `sessionManager` | `MailSessionManager`——账户到会话的懒连接池 |
| `composerService` | `MailComposerService`——发送编排 |
| `agentToolService` | `MailAgentToolService`——Agent 工具执行入口 |

### 服务层

| 类型 | 说明 |
|------|------|
| `MailAccountStore` | 账户配置持久化：配置本体（不含密码）落在 `accounts.plist`，密码按账户 ID 存入系统 Keychain；提供 `loadAccounts` / `saveAccounts` / `upsertAccount` / `deleteAccount` / `password(for:)` |
| `MailAccountDraft` | 账户表单的可变编辑模型（添加 / 编辑共用），`toConfig(id:)` 转为不含密码的 `MailAccountConfig`；`applyPresetDefaults()` 按服务商预设预填 |
| `MailAccountDraftError` | 表单校验错误（端口范围、空字段等） |
| `MailProviderPreset` | 常见服务商预设（Gmail 等），提供 IMAP/SMTP 主机端口、TLS、用户名默认值，并可由主机名 `infer(imapHost:)` 反推 |
| `MailSessionManager` | `actor`，账户 → 会话池：懒连接、断线重连、`disconnect(accountID:)`、`disconnectAll()`、`activeCount` |
| `MailSyncService` | `actor`，增量同步：以缓存最大 UID 为游标拉取并 upsert 摘要；`fullSync` 模式拉全量并清理远端已删除条目；返回 `MailSyncStats` |
| `MailCacheService` | `actor` + SwiftData 缓存：以 `accountID + folder + uid` 唯一存取摘要与正文，提供未读计数与 LIKE 全文搜索 |
| `MailCacheItem` | SwiftData 缓存条目（摘要 / 正文扁平投影） |
| `MailComposerService` | `actor`，发送编排：`MimeMessageBuilder` → SMTP 发送 → 成功后 IMAP APPEND 到已发送文件夹（失败降级：仅本地记录，不阻断成功态） |
| `MailDraftStore` | 草稿落盘 actor：文本每次编辑重写，附件集合变化时才重新编码 |
| `MailPluginLocalStore` | 插件级偏好存储（`preferences.plist`），如远程图片加载确认、未读角标开关 |
| `MailPluginRuntime` | 运行时路径：`fallbackDataDirectory()` 只在 `StorageProviding` 未注册时使用 |

### Agent 工具

`MailAgentToolService` 是账户 / 列表 / 阅读 / 搜索 / 发送的共享执行入口。工具分级：
list / read / search 为 `.safe`（只读，可并行），send 为 `.high`（需审批）。

| 工具名 | 说明 |
|--------|------|
| `mail_list_accounts` | 列出已配置账户；其余工具的 `account_id` 引用本工具返回的 id |
| `mail_list_messages` | 列出最近邮件 |
| `mail_read_message` | 读取指定邮件正文 |
| `mail_search_messages` | 搜索邮件 |
| `mail_send_message` | 发送邮件 |

### 视图

| 视图 | 说明 |
|------|------|
| `MailWorkspaceView` | 三栏工作区（文件夹树 / 邮件列表 / 阅读窗格） |
| `MailFolderSidebarView` | 账户分组 + 文件夹列表 + 未读徽标 |
| `MailListView` | 搜索框 + 未读加粗行 + 分页加载 + 下拉刷新 |
| `MailReaderView` | 阅读窗格（头部信息 + 操作条 + 正文 + 附件条） |
| `MailHTMLContentView` | WKWebView 封装：禁 JS，默认经 CSP 拦截全部远程子资源，用户点击「加载远程内容」才放行 |
| `MailAttachmentBarView` | 附件列表（图标 / 文件名 / 大小） |
| `MailComposeView` / `MailComposeViewModel` | 撰写视图与 ViewModel（新写 / 回复 / 转发三模式 + 本地草稿自动保存 + 发送状态机） |
| `MailAccountFormView` | 账户添加 / 编辑表单（服务商预设预填、连接测试、保存时密码写入 Keychain） |
| `MailSettingsView` | 邮件账户设置页（账户列表 + 添加 / 编辑入口） |

### 能力要点

- **凭据安全**：账户配置不含密码，密码单独存入系统 Keychain；序列化与日志路径都不携带密码。
- **离线可用**：增量同步的摘要与正文写入本地缓存，未读计数与 LIKE 全文搜索都基于缓存，离线仍可浏览与搜索。
- **HTML 安全**：阅读窗格禁 JS，默认拦截远程图片 / 样式 / 字体，仅在用户显式点击后放行。
- **发送失败降级**：SMTP 发送成功但 APPEND 到「已发送」失败时，只做本地记录，不把整体状态判为失败。
- **测试隔离**：存储目标是构造参数，测试传临时目录 + stub backend，完全不触碰用户真实数据。

### 目录结构

```
Sources/PluginMail/
├── MailPlugin.swift               # 插件入口（装配层）
├── Agent/MailAgentTools.swift     # Agent 工具服务与 5 个工具定义
├── Services/
│   ├── MailAccountStore.swift     # 账户配置 + Keychain 密码
│   ├── MailAccountDraft.swift     # 表单编辑模型与校验
│   ├── MailProviderPreset.swift   # 服务商预设
│   ├── MailSessionManager.swift   # 账户 → 会话池
│   ├── MailSyncService.swift      # 增量同步
│   ├── MailCacheService.swift     # SwiftData 本地缓存
│   ├── MailCacheItem.swift        # 缓存条目模型
│   ├── MailComposerService.swift  # 发送编排
│   └── MailDraftStore.swift       # 草稿落盘
├── Support/
│   ├── MailPluginLocalStore.swift # UI 级偏好
│   ├── MailPluginRuntime.swift    # 运行时路径
│   └── PluginLocalization.swift   # 本地化
└── Views/                         # 工作区、侧栏、列表、阅读、撰写、账户表单、设置
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `KitMail` → `MailSessionServing` / `MailCoreAdapterFactory` / `MimeMessageBuilder` / 邮件模型 | IMAP / SMTP 会话、MIME 构建与数据模型（第三方 `MailCore2` 类型不外泄） |
| `LumiProviders` → `ProviderContentView` / `ProviderRailView` / `ProviderRootView` / `ProviderToolbar` / `ProviderActivityBar` / `ProviderChatSection` / `ProviderStorage` | 活动栏、内容视图、侧边栏、工具栏与插件数据目录 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 / 撤回 Agent 邮件工具 |
| `LumiKitKeychain` → `KitKeychain` | 账户密码存储 |
| `LumiSettings` → `ProviderSettingView` | 设置页入口 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginMail"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginMail"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginMail

// 注册插件
let plugin = MailPlugin()
kernel.registerPlugin(plugin)

// 使用会话管理器连接账户（凭据从 Keychain 取）
let account = plugin.accountStore.loadAccounts().first
if let account {
    let session = try await plugin.sessionManager.session(for: account)
    let folders = try await session.listFolders()
    print(folders.map(\.path))
}
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖账户存储、草稿落盘、缓存读写、增量同步与会话管理，均使用临时目录与 stub 后端，不依赖真实邮件服务器。

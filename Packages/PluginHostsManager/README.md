# PluginHostsManager

hosts 文件管理插件：以图形界面查看、编辑、启停 `/etc/hosts` 条目，
支持分组、搜索、注释保留与提权保存。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginHostsManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `HostsManagerPlugin` | 插件入口（`SuperPlugin`）：注册 ActivityBar 入口、主内容与文档条目 |
| `HostsManagerViewModel` | 列表状态：加载 / 保存 / 重试 / 增删 / 启停条目、搜索过滤、合法性校验 |
| `HostsFileService` | 读写 `/etc/hosts`：读取走后台线程，保存走临时文件 + `osascript` 提权安装 |
| `HostsParser` | hosts 文本解析器：把每行解析为 `HostEntry` |
| `HostEntry` | 一行 hosts 的结构化表示（条目 / 注释 / 空行 / 分组头） |
| `HostEntryType` | 行类型：`entry(ip:domains:isEnabled:comment:)` / `comment` / `empty` / `groupHeader` |
| `HostsManagerView` | 主内容视图（列表 + 搜索 + 工具栏） |
| `HostRowView` / `HostAddView` | 单行视图与新增条目表单 |

### 行为要点

- **无损往返**：不能解析成条目的行按原文保留为 `.comment`，
  保存时不会给它加 `# ` 前缀——那会在下次保存时悄悄禁用一条生效中的配置。
- **分组支持**：`# GROUP: Name` 形式的注释被识别为 `groupHeader`。
- **启停即注释**：停用条目时把内容注释掉，重新启用时还原。
- **提权保存**：先写入临时文件，再用 `NSAppleScript` 以管理员权限
  `cp && chmod 644 && rm` 覆盖 `/etc/hosts`；无论成功、失败还是用户取消授权，
  都在返回前尽力删除临时文件。
- **不在主线程做文件 IO**：读取与写入都在后台线程执行。
- **重试**：保存失败（用户取消授权等）后可调用 `retry()` 重试。

### 目录结构

```text
Sources/PluginHostsManager/
├── HostsManagerPlugin.swift   # 插件入口：SuperPlugin 装配
├── Models/
│   └── HostModel.swift        # HostEntry / HostEntryType / HostsParser
├── Services/
│   ├── HostsFileService.swift # /etc/hosts 读写与提权安装
│   └── PluginLocalization.swift
├── ViewModels/
│   └── HostsManagerViewModel.swift
└── Views/
    ├── HostsManagerView.swift # 主内容
    ├── HostsManagerAboutView.swift
    └── HostsManagerManualView.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginHostsManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginHostsManager"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` /
  `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView`：
  入口、主内容与文档贡献点。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginHostsManager

// 宿主装配
kernel.registerPlugin(HostsManagerPlugin())

// 独立使用解析器（纯函数，便于测试）
let entries = HostsParser.parse(content: """
# GROUP: 内网
127.0.0.1 example.com
# 10.0.0.1 disabled.example.com
""")
entries.map(\.type)
// [.groupHeader("内网"), .entry(ip: "127.0.0.1", domains: ["example.com"], isEnabled: true, comment: nil), ...]
```

## Testing

From this package directory:

```sh
swift test
```

# PluginMemory

**记忆插件**：把值得长期保留的信息持久化为 Markdown 记忆文件，供 Agent 在后续对话中召回；同时支持回合结束后的**自动抽取**与**常驻记忆索引注入**。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMemory`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `MemoryPlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.memory`，`order = 89`，分类 `.chat`，策略 `.alwaysOn` |
| `MemoryFileStorage` | `actor` 隔离的记忆文件存储：`save` / `load` / `list` / `delete` |
| `MemoryItem` | 记忆条目模型：`id` / `type` / `name` / `description` / `content` / 时间戳 / 文件路径 |
| `MemoryType` | 记忆类型：`user`、`feedback`、`project`、`reference`（与 Claude Code memdir 一致） |
| `MemoryScope` | 记忆作用域：`global` / `project` |
| `MemoryError` | 错误枚举：ID 非法、存储不可用、未找到 |
| `MemoryExtractionScheduler` | 回合结束后的后台抽取调度（包内可见） |
| `MemoryExtractionPrompt` / `MemoryCandidate` / `MemoryExtractionRoute` | 抽取提示词与候选解析（包内可见） |
| `MemoryResidentContext` / `MemoryIndexRenderer` | 常驻记忆索引、回合开始预取与索引渲染（包内可见） |
| `MemoryLifecycleHooks` | 回合开始/结束与 will-send-to-LLM 钩子桥接（包内可见） |
| `MemoryListFilter` | 记忆列表过滤纯函数（包内可见） |
| `MemorySettingsView` | 设置页：左侧记忆列表 + 右侧详情 |

### 提供的工具

| 工具名 | 类型 | 必填参数 | 说明 |
|--------|------|----------|------|
| `save_memory` | `SaveMemoryTool` | `id`、`name`、`content` | 保存 / 更新一条记忆 |
| `recall_memory` | `RecallMemoryTool` | `id` | 按 ID 读取记忆全文 |
| `list_memories` | `ListMemoriesTool` | 无 | 按作用域列出记忆 |
| `delete_memory` | `DeleteMemoryTool` | `id` | 删除记忆 |

### 行为要点

- **存储布局**：记忆根目录为插件数据目录（`<数据根>/Memory`，旧目录名 `Memory` 参与数据迁移），记忆文件为 Markdown（frontmatter 元数据 + 正文），按 `global` / `projects` 分目录；项目作用域的目录名由项目路径清洗得到。
- **设置入口**：在 `SettingViewProviding` 注册「Memories」条目（`order = 150`），`onShutdown` 撤回。
- **自动抽取**：`onBoot` 中若能解析 `LifecycleHooksProviding` / `MessageManaging` / `ConversationManaging` / `LLMManaging`，则接线自动抽取；依赖缺失只记录日志，四个显式工具与设置页仍可用。
  - 只在 `.completed` 回合触发；失败 / 取消 / 挂起不抽取。
  - 同一会话连续回合会**合并**：进行中最多一个任务，新回合只登记重跑标记，结束后补跑一次。
  - 重试上限 2 次，失败不向上传播；抽取结果按名称去重，命中既有记忆则更新原条目而不是新建。
  - 抽取路由优先用会话供应商声明的**轻量模型**（utility model），回退会话主模型；都解析不到则不抽取，不跨供应商传数据。
  - 低于 40 字符的回合视为无实质内容，不触发抽取；单次输入上限 8000 字符，超长只取尾部。
- **常驻索引**：回合开始时异步预取与最新用户消息词面重叠度最高的 3 条记忆（全文上限 800 字符）；`willSendToLLM` 走同步查询，**永远不等待磁盘或模型**。记忆写入/删除后索引缓存失效重建。
- **索引渲染**：`MemoryIndexRenderer.render(items:budgetTokens:)` 按 token 预算输出有界索引文本；无记忆时不注入任何内容。
- **跳过抽取**：`MemoryPlugin.skipNextAutomaticExtraction(for:)` 可跳过指定会话下一次完成回合的自动抽取（对齐 `memoryExtraction: "skip"`），显式记忆工具不受影响。

### 目录结构

```
Sources/PluginMemory/
├── MemoryPlugin.swift                  # 插件入口：存储、工具、设置页、自动抽取接线
├── Models/MemoryModels.swift           # MemoryItem / MemoryType / MemoryScope / MemoryError
├── Tools/
│   ├── SaveMemoryTool.swift
│   ├── RecallMemoryTool.swift
│   ├── ListMemoriesTool.swift
│   ├── DeleteMemoryTool.swift
│   └── MemoryToolSupport.swift
├── Services/
│   ├── MemoryFileStorage.swift         # 记忆文件读写与目录布局
│   └── MemoryListFilter.swift          # 列表过滤纯函数
├── Extraction/
│   ├── MemoryExtractionScheduler.swift # 后台抽取调度
│   ├── MemoryExtractionPrompt.swift    # 抽取提示词与输入构造
│   └── MemoryExtractionModels.swift    # 候选解析与路由
├── Resident/
│   ├── MemoryResidentContext.swift     # 常驻索引与预取
│   └── MemoryIndexRenderer.swift       # 索引文本渲染
├── Hooks/MemoryLifecycleHooks.swift    # 回合钩子桥接
├── Capabilities/MemoryProjectCapability.swift  # 项目路径能力适配
├── Views/MemorySettingsView.swift      # 设置页
└── Support/PluginLocalization.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，插件数据目录（记忆根） |
| `LumiProviders` → `ProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除四个记忆工具 |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，项目作用域记忆的路径解析 |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，会话项目与模型 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging`，抽取使用的轻量模型路由 |
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | 回合开始/结束与 will-send-to-LLM 钩子 |
| `LumiProviders` → `ProviderMessage` | `Message` 类型与消息快照 |
| `LumiSettings` → `ProviderSettingView` | `SettingViewProviding`，注册记忆设置页 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiKitLLM` → `KitLLM` | `LLMRequest` / `LLMResponse` 等抽取请求类型 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` / `LumiKernel` | UI 组件、本地化、日志、内核契约 |

```swift
dependencies: [
    .package(path: "../PluginMemory"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginMemory"]),
]
```

### 使用示例

```swift
import PluginMemory

// 注册插件（由 Factory* 统一装配）
let plugin = MemoryPlugin()
kernel.registerPlugin(plugin)

// 显式跳过某会话的下一次自动抽取
plugin.skipNextAutomaticExtraction(for: conversationID)
```

记忆读写通过 Agent 工具完成；直接使用存储层也可以：

```swift
let storage = MemoryFileStorage(rootURL: rootURL)
try await storage.save(
    id: "prefer-swift-concurrency",
    type: .user,
    name: "偏好 Swift Concurrency",
    description: "用户偏好用 async/await 而不是回调",
    content: "写并发代码时优先使用 async/await。",
    scope: .global,
    projectPath: nil
)
let items = try await storage.list(scope: .global, projectPath: nil)
```

## Testing

From this package directory:

```sh
swift test
```

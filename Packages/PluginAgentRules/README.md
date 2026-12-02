# PluginAgentRules

管理项目级 **Agent 规则文档**（`.lumi/rules/*.md`）：提供设置页与 Chat 工具栏入口、两个 Agent 工具，并在每次 LLM 请求前把规则注入 system prompt。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAgentRules`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `AgentRulesPlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.agent-rules`，`order = 50`，策略 `.alwaysOn` |
| `AgentRulesService` | `actor` 隔离的规则文件服务：列出 / 读取 / 创建规则 |
| `AgentRule` | 完整规则模型（含内容、大小、创建与修改时间、路径） |
| `AgentRuleMetadata` | 规则元信息（不含内容） |
| `AgentRulesError` | 错误枚举：目录缺失、不是目录、目录不可读、文件不存在、已存在、格式非法、路径穿越 |
| `AgentRulePromptBuilder` | 把项目规则与插件贡献规则拼装成 system prompt，并按 token 预算截断 |
| `AgentRulesRuntime` | 运行时持有（当前项目 `ProjectProviding`、插件配置目录注入） |
| `AgentRulesViewModel` / `AgentRulesToolbarViewModel` | 设置页与工具栏的状态源 |
| `AgentRulesChange` / `Notification.Name.agentRulesDidChange` | 规则变更通知，携带 `projectPathKey` |

### 提供的工具

| 工具名 | 类型 | 风险等级 | 参数 | 说明 |
|--------|------|----------|------|------|
| `list_agent_rules` | `ListAgentRulesTool` | `.low` | `project_path`（可选）、`limit`（0–100） | 列出规则元信息，返回 JSON（`count` + `rules`） |
| `create_agent_rule` | `CreateAgentRuleTool` | `.medium` | `filename`、`title`（必填）、`content`、`project_path`（可选） | 在 `.lumi/rules` 下创建 Markdown 规则并广播变更通知 |

两个工具都实现了 `executeResult(context:arguments:)`，会优先使用「工具调用所属会话绑定的项目」，其次才是显式 `project_path`，最后回退到当前项目。

### 视图

| 视图 | 说明 |
|------|------|
| `AgentRulesSettingsView` | 设置页：左侧项目列表，右侧所选项目的规则列表 |
| `AgentRulesListView` | Chat 工具栏弹出的规则列表，支持搜索与规则详情 |
| `AgentRuleRowView` | 单条规则行 |
| `AgentRulesChatToolbarView` | Chat 区工具栏入口按钮 |

### 行为要点

- **目录约定**：写入只落 `.lumi/rules`；读取同时兼容历史目录 `.agent/rules`，同名以 `.lumi` 为准，旧项目无需迁移即可继续使用。
- **路径安全**：`safeRuleFileURL` 拒绝绝对路径与 `..`，并在标准化与解析符号链接后再次确认目标仍位于规则根目录内。
- **拒绝隐藏名**：创建规则时拒绝任何以 `.` 开头的路径成分——列举与注入都跳过隐藏文件，隐藏规则永远不会生效（回归 #810）。
- **标题与描述**：从 Markdown 一级标题提取标题，标题后第一段非空文本作为描述（最多 200 字符）。
- **规则注入**：`AgentRuleInjectionHook` 注册在 `LifecycleHooksProviding` 的 will-send-to-LLM 钩子上，按**请求所属会话**绑定的项目解析规则，避免并发切换会话时串入别的项目规则。
- **注入预算**：`AgentRulePromptBuilder.buildPrompt(..., maxTokens:)` 依据 `context.injectedContentTokenBudget` 收口，项目规则优先于插件规则，相同 ID 只注入一次，超预算时按顺序装入并在最后一条截断。
- **数据迁移**：`migrateData(context:)` 把旧版共用目录 `Lumi/PluginSettings/AgentRules.plist` 复制到插件专属目录（复制不移动、目标已存在不覆盖）。

### 目录结构

```
Sources/PluginAgentRules/
├── AgentRulesPlugin.swift              # 插件入口：注册工具/设置页/工具栏/注入钩子
├── Models/AgentRule.swift              # AgentRule、AgentRuleMetadata
├── Tools/
│   ├── ListAgentRulesTool.swift        # list_agent_rules
│   └── CreateAgentRuleTool.swift       # create_agent_rule
├── Services/
│   ├── AgentRulesService.swift         # 规则文件的读写与创建
│   ├── AgentRulePromptBuilder.swift    # 规则 → system prompt（带预算截断）
│   ├── AgentRulesRuntime.swift         # 当前项目与配置目录持有
│   ├── AgentRulesPluginLocalStore.swift
│   └── PluginLocalization.swift
├── Hooks/AgentRuleInjectionHook.swift  # will-send-to-LLM 注入
├── Observers/
│   ├── AgentRulesProjectObserver.swift
│   └── AgentRulesToolbarProjectObserver.swift
├── ViewModels/
│   ├── AgentRulesViewModel.swift
│   └── AgentRulesToolbarViewModel.swift
└── Views/
    ├── AgentRulesSettingsView.swift
    ├── AgentRulesListView.swift
    ├── AgentRulesChatToolbarView.swift
    └── AgentRuleRowView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderAgentRules` | `AgentRuleProviding` / `AgentRuleDefinition`，其他插件贡献规则的契约 |
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，获取插件专属数据目录 |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，当前项目与项目列表 |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，按会话解析项目路径 |
| `LumiProviders` → `ProviderChatSection` | `ChatSectionProviding`，注册 Chat 工具栏入口 |
| `LumiSettings` → `ProviderSettingView` | `SettingViewProviding`，注册设置页 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除两个工具 |
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | will-send-to-LLM 注入钩子 |
| `LumiProviderLLMContext` → `ProviderLLMContext` | `LLMContextTokenEstimator`，注入预算估算 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiKitLLM` → `KitLLM` | `LLMMessage` 等 LLM 类型 |
| `LumiUI` | 设置页与工具栏的通用 UI 组件 |
| `LumiLocalization` → `LumiLocalizationKit` | 本地化字符串 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离目录守卫 |

```swift
dependencies: [
    .package(path: "../PluginAgentRules"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAgentRules"]),
]
```

### 使用示例

```swift
import PluginAgentRules

// 直接使用规则服务
let rules = try await AgentRulesService.shared.listRules(projectPath: "/path/to/project")
for rule in rules {
    print(rule.title, rule.formattedFileSize)
}

// 构建注入用的 system prompt（受 token 预算约束）
if let prompt = AgentRulePromptBuilder.buildPrompt(
    projectRules: AgentRulesService.shared.loadRuleDefinitions(projectPath: "/path/to/project"),
    contributedRules: [],
    maxTokens: 2_000
) {
    print(prompt)
}
```

在宿主中注册插件（由 `Factory*` 统一装配）：

```swift
let plugin = AgentRulesPlugin()
kernel.registerPlugin(plugin)
```

## Testing

From this package directory:

```sh
swift test
```

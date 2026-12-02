# PluginSkill

**技能（Skill）插件**：聚合「插件贡献 + 内置 + 项目」三层技能，注入 LLM 的 system prompt，并提供技能的增删改查工具与设置页 / 工具栏入口。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginSkill`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginSkill` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginSkill`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `SkillPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.skill`，`order = 51`，分类 `.core`，阶段 `.stable`，策略 `.alwaysOn` |
| `SkillService` | 技能服务：项目层扫描 + 三层合并 + 缓存；提供 `listSkills` / `listBuiltinSkills` / 缓存失效 |
| `SkillScanner` / `SkillScanning` | 项目技能扫描器，读取 `.lumi/skills/`（兼容历史目录 `.agent/skills/`），按技能名去重并排序 |
| `BuiltinSkillCatalog` / `BuiltinSkillProviding` | 内置技能目录加载（随包携带 `Resources/BuiltinSkills/`，如 `swiftui-standards`） |
| `StaticSkillContributor` / `SkillContributing` | 技能贡献者，把内置技能作为 contributor 注入 `SkillProviding` |
| `SkillMergePolicy` | 三层技能的合并策略（同名去重、优先级） |
| `SkillPromptBuilder` | 生成注入到 system prompt 的技能清单文本 |
| `SkillInjectionHook` | `willSendToLLM` 钩子：叠加项目层技能并注入瞬态 system 消息（不落库，仅本次请求生效） |
| `SkillRuntime` | 运行时上下文：注入当前项目引用 |
| `SkillCreationService` | 技能的创建 / 读取 / 更新 / 删除，含名称净化与写入目标校验 |
| `SkillCreationError` | 技能 CRUD 的错误类型（`LocalizedError`） |
| `SkillChatToolbarViewModel` / `SkillChatToolbarObserver` | Chat 工具栏技能入口的状态与观察者 |
| `SkillSettingsViewModel` / `SkillSettingsObserver` | 设置页（项目列表 + 每个项目的技能）状态与观察者 |
| `SkillListView` / `SkillRowView` / `SkillSettingsView` | 技能列表、行视图与设置页视图 |

### 提供的工具

| 工具名 | 类型 | 说明 |
|--------|------|------|
| `list_skills` | `ListSkillsTool` | 列出可用技能（插件贡献 + 内置 + 项目） |
| `read_skill` | `ReadSkillTool` | 读取指定技能正文 |
| `create_skill` | `CreateSkillTool` | 新建技能 |
| `update_skill` | `UpdateSkillTool` | 更新技能 |
| `delete_skill` | `DeleteSkillTool` | 删除技能 |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 内置技能 contributor `com.coffic.lumi.plugin.skill.builtin` | `SkillProviding` | 与其它插件贡献技能走同一通道；`onShutdown` 时撤回 |
| `willSendToLLM` 钩子 | `LifecycleHooksProviding` | 注入可用技能清单 |
| 5 个技能 CRUD 工具 | `ToolManagerProviding` | 以 `pluginID: id` 注册，卸载时按实例撤回 |
| 设置项 `com.coffic.lumi.plugin.skill.settings` | `SettingViewProviding` | 标题「Skills」，图标 `sparkles`，`order = 51` |
| Chat 工具栏条目 `com.coffic.lumi.plugin.skill.toolbar` | `ChatSectionProviding` | `placement: .toolbarTrailing`，`order = 51` |

### 行为要点

- **三层技能合并**：插件贡献（`SkillProviding`）→ 内置 → 项目层；同名时按 `SkillMergePolicy` 处理。
- **降级策略**：缺少 `SkillProviding` 时只依赖项目层技能；缺少 `ProjectProviding` 时设置页不展示项目列表，功能其余部分照常。
- **瞬态注入**：技能清单以瞬态 system 消息注入，只对本次请求生效，不写入消息库。
- **路径安全**：技能名经 `sanitize` 净化，写入目标经 `ensureWritableTarget` 校验，避免越界写入。
- **缓存**：`SkillService` 对扫描结果做缓存，目录变更时按项目路径失效。
- **可卸载**：`onShutdown` 撤回内置 contributor、5 个工具、设置项与工具栏条目，并重置 `SkillRuntime`。

### 目录结构

```
Modules/PluginSkill/
├── Sources/PluginSkill/
│   ├── SkillPlugin.swift             # 插件入口
│   ├── SkillService.swift            # 三层合并与缓存
│   ├── SkillPromptBuilder.swift      # prompt 注入文本
│   ├── Hooks/SkillInjectionHook.swift
│   ├── Services/SkillRuntime.swift / SkillCreationService.swift
│   ├── Models/SkillCreationError.swift
│   ├── Tools/                        # 5 个技能工具 + 支撑类型
│   ├── ViewModels/                   # 工具栏与设置页 ViewModel
│   ├── Views/                        # 技能列表 / 行 / 设置页
│   └── Observers/                    # 工具栏与设置页观察者
└── Resources/
    ├── BuiltinSkills/swiftui-standards/{SKILL.md, metadata.json}
    └── Localizable.xcstrings
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderSkill` | `SkillProviding`、`SkillMetadata`、`SkillDirectoryLoader` 等契约 |
| `LumiProviders` → `ProviderChatSection` / `ProviderConversation` / `ProviderProject` | 工具栏条目、会话（项目绑定）、当前项目 |
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | `willSendToLLM` 钩子 |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 5 个技能工具 |
| `LumiSettings` → `ProviderSettingView` | 贡献设置项 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiKitLLM` → `KitLLM` | 模型相关类型 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核契约、UI 组件、本地化、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginSkill", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import ProviderSkill

// 插件把内置技能作为 contributor 注入 SkillProviding
guard let skills = kernel.resolveProvider((any SkillProviding).self) else { return }
print(skills.allSkills().map(\.name))
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

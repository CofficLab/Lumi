# PluginPrototypeDesigner

用相连的 HTML 屏幕草绘产品原型：Agent 可通过工具创建 / 读取 / 校验 / 修改屏幕，
并导出为 PNG。

画面用 HTML/CSS 承载，`manifest.json` 存结构与跳转索引；渲染复用 `KitHTMLPreview`
的 `WKWebView` 管线。

## Package

- Product: `PluginPrototypeDesigner`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `PrototypeDesignerPlugin` | 插件主体（`SuperPlugin`）。注册 ActivityBar 入口、Rail 标签页、Agent 工具、Skill / Rule 贡献者与提示词建议 |
| `PrototypeDesignerSkillContributor` | `SkillContributing` 实现，从插件资源目录 `Resources/Skills/prototype-designer/` 加载原型设计指南技能 |
| `PrototypeDesignerRuleContributor` | `AgentRuleContributing` 实现，从 `Resources/AgentRules/prototype-designer-workflow.md` 加载 Agent 工作流规则 |
| `ConversationScopedPrototypeTool` | 内部装饰器：把工具调用所属会话绑定的项目作为执行期默认值注入，不改变各工具的公开 schema |
| `PrototypeElementConversationAction` | 内部辅助：把当前屏幕的 HTML 文件引用发送到对话输入框 |
| `WorkspaceStore` | 内部状态容器：当前项目下的原型项目列表、选中项目与选中屏幕、错误与导出结果 |

### Agent 工具（17 个）

全部经 `ConversationScopedPrototypeTool` 包装后注册到 `ProviderToolManager`：

| 分类 | 工具名 |
|------|--------|
| 项目 | `prototype_list_projects`、`prototype_create_project`、`prototype_read_project`、`prototype_update_project`、`prototype_delete_project` |
| 屏幕 | `prototype_add_screen`、`prototype_duplicate_screen`、`prototype_delete_screen`、`prototype_reorder_screens`、`prototype_set_start_screen` |
| HTML 编辑 | `prototype_read_html`、`prototype_replace_html`、`prototype_patch_html` |
| 预览 / 资源 / 交付 | `prototype_preview_screen`、`prototype_import_asset`、`prototype_lint`、`prototype_export` |

### 能力要点

- **存储位置**：原型项目存放在当前项目的 `.lumi/prototype` 目录下；
  未打开项目时所有工具返回「需要先打开项目」。目录在真正写入时才创建，
  避免打开项目就留下空的 `.lumi/prototype`。
- **项目跟随**：插件持有 `PrototypeDesignerProjectObserver`，
  当前项目变化时更新运行时存储目录并刷新工作区。
- **会话级项目作用域**：工具调用使用其所属会话绑定的项目，
  即使用户在回合进行中切换了选中会话也不会串项目。
- **导出安全性**：`prototype_export` 先在暂存目录渲染所有屏幕，全部成功后再原子安装，
  避免半成品导出；需要显式的 `outputDirectory`，`overwrite` 为真时风险等级升为 `.high`。
- **界面**：左侧 Rail 展示原型项目树（`PrototypeRailView`），
  右侧内容区是设计器视图（`PrototypeDesignerView`）+ 顶部工具栏
  （显示风格、设备尺寸与跳转链接数量）；预览由 `KitHTMLPreview` 渲染。
- **界面挂载顺序**：必须先注册 Rail 标签页再注册 ActivityBar 条目，
  否则首次激活回调找不到贡献。
- **聊天区联动**：激活时设置独立的 ChatSection 上下文与宽度档案；
  卸载时撤回工具、Skill、Rule 贡献者并恢复界面状态。

## 目录结构

```
Sources/PluginPrototypeDesigner/
├── PrototypeDesignerPlugin.swift              # 插件主体与工具清单
├── PrototypeDesignerSkillContributor.swift    # Skill 贡献者
├── PrototypeDesignerRuleContributor.swift     # Agent Rule 贡献者
├── Conversation/
│   └── PrototypeElementConversationAction.swift # 屏幕 HTML 发送到对话
├── Observers/
│   └── PrototypeDesignerProjectObserver.swift # 当前项目变化观察
├── Services/
│   ├── PrototypeDesignerRuntime.swift         # 运行时状态与项目存储目录
│   └── PrototypeLocalization.swift
├── Tools/                                     # 17 个 Agent 工具 + PrototypeToolSupport
├── ViewModels/
│   └── WorkspaceStore.swift                   # 原型项目列表与选中状态
└── Views/
    ├── PrototypeDesignerView.swift            # 主设计器视图
    ├── PrototypeDesignerToolbar.swift         # 顶部工具栏
    ├── PrototypeRailView.swift                # 左侧原型树
    ├── PrototypeTreeView.swift                # 树形结构
    ├── PrototypeSelectionView.swift           # 项目/屏幕选择
    ├── PrototypeScreenRowView.swift           # 屏幕行
    ├── PrototypeAboutView.swift
    └── PrototypeManualView.swift
```

## 与 KitPrototype 的关系

数据模型、画板尺寸、HTML 校验与导出能力由 `KitPrototype` 承担；
本插件负责 Agent 工具暴露、规则贡献与界面集成。

`KitPrototype` 提供：`PrototypeProject` / `PrototypeScreen` / `PrototypeResolvedScreen`
等模型、`PrototypeDeviceKind` / `PrototypeStyle` 画板与风格枚举、
`PrototypeDocumentStore`（`manifest.json` 读写）、`PrototypeHTMLLinter`（校验）、
`PrototypeHTMLExporter` 与 `PrototypeExportNaming`（导出）。

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `KitAgentTool` | `SuperAgentTool` 协议与工具执行上下文 |
| `KitPrototype`（本地路径依赖） | 原型数据模型、存储、校验与导出 |
| `KitHTMLPreview`（本地路径依赖） | `WKWebView` 预览渲染管线 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` / `ProviderProject` / `ProviderToast` / `ProviderPromptSuggestion` / `ProviderConversationInput` / `ProviderSkill` / `ProviderAgentRules` |
| `LumiProviderToolManager` | `ProviderToolManager`：Agent 工具注册表 |

```swift
dependencies: [
    .package(path: "../PluginPrototypeDesigner"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginPrototypeDesigner"]),
]
```

### 使用示例

```swift
import PluginPrototypeDesigner
import KitAgentTool

// 插件在宿主中注册（onBoot 时自动注册 17 个原型工具）
let plugin = PrototypeDesignerPlugin()
kernel.registerPlugin(plugin)

// 插件贡献的 Agent 工具清单
for tool in PrototypeDesignerPlugin.agentTools {
    print(tool.name)   // 例如 prototype_create_project、prototype_add_screen
}

// 直接调用某个工具
let tool = PrototypeDesignerPlugin.agentTools.first { $0.name == "prototype_create_project" }
let output = try await tool?.execute(arguments: [:])
```

## Testing

From this package directory:

```sh
swift test
```

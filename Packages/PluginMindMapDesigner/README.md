# PluginMindMapDesigner

思维导图设计插件：用「扁平节点数组 + `parentId`」的有根树模型描述结构，
在 SwiftUI 画布上按**分层整洁树**算法实时布局（双侧 / 仅向右 / 向下三种展开方向），
并支持 Markdown 大纲与 JSON 的导入导出。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMindMapDesigner`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `MindMap` | 一张导图：`id` / `title` / `nodes` / `layoutDirection` / 时间戳，`Codable` |
| `MindMapNode` | 节点：`id` / `parentId` / `text` / `note` / `color` / `collapsed` |
| `MindMapLayoutDirection` | 展开方向：`bilateral`（双侧）、`right`（仅向右）、`down`（向下） |
| `MindMapStore` | 文档仓库（`ObservableObject`）：导图列表、选中、增删改节点、移动节点、导入 Markdown、撤销 / 重做 |
| `MindMapLayoutEngine` | 「分层整洁树」布局引擎：节点宽度按文本测量，垂直按子树高度堆叠，父节点居中于子节点跨度 |
| `MindMapLayoutConfig` / `MindMapNodeLayout` | 布局参数（字号、节点高度、内边距、兄弟间距、层级间距）与单节点布局结果 |
| `MindMapMarkdownCodec` | Markdown 缩进大纲 ⇄ 导图的双向编解码 |
| `MindMapFileExporter` | 导出为 `.md` / `.json`（稳定排序 + ISO8601），支持后台原子写入 |
| `MindMapFileStore` | 磁盘读写、状态探测（`MindMapDiskState`）、文件名规则 |
| `MindMapLayoutCache` | 布局结果缓存，避免重复测量 |
| `MindMapScope` | 存储作用域，目前为 `.project`（项目内 `.lumi/mind-map`） |
| `MindMapDesignerPlugin` | `SuperPlugin` 入口：注册工具 / Rail / ActivityBar / Docs / Skill |

### Agent 工具

| 工具 | 说明 |
|------|------|
| `list_mind_maps` | 列出项目内的导图 |
| `create_mind_map` | 新建导图（标题 / 根节点文本 / 展开方向） |
| `add_child_node` | 给指定节点批量添加子节点 |
| `update_node` | 修改节点文本 / 备注 / 颜色 / 折叠状态 |
| `delete_node` | 删除节点（含子树） |
| `move_node` | 移动节点到新父节点，自动检测成环 |
| `save_mind_map` | 保存导图到项目存储 |
| `load_mind_map` | 按 ID 载入导图 |
| `export_mind_map` | 导出为 Markdown 大纲或 JSON 文本 |
| `import_outline` | 从 Markdown 大纲导入成导图 |

所有工具都通过 `ConversationScopedMindMapTool` 包装，**按「调用所属对话绑定的项目」读写**，
避免多对话并行时写进另一个项目。

### 目录结构

```
Sources/PluginMindMapDesigner/
├── MindMapDesignerPlugin.swift           # SuperPlugin 入口与 Provider 装配
├── MindMapDesignerSkillContributor.swift  # Skill 贡献者
├── Models/MindMap.swift                  # 导图与节点模型、展开方向
├── Services/
│   ├── MindMapDesignerRuntime.swift      # 运行时：项目目录绑定
│   ├── MindMapStore.swift                # 文档仓库与撤销 / 重做
│   ├── MindMapFileStore.swift            # 磁盘读写
│   ├── MindMapLayoutEngine.swift         # 分层整洁树布局
│   ├── MindMapLayoutCache.swift          # 布局缓存
│   ├── MindMapMarkdownCodec.swift        # Markdown 大纲编解码
│   ├── MindMapFileExporter.swift         # 导出（md / json）
│   └── MindMapLocalization.swift         # 本地化文案
├── Tools/                                # 10 个 SuperAgentTool + MindMapToolSupport
├── Views/
│   ├── MindMapCanvas.swift               # 画布：连接层 / 编辑 / 手势
│   ├── MindMapNodeView.swift             # 节点视图
│   ├── MindMapDesignerView.swift         # 主工作区
│   ├── MindMapRailView.swift / MindMapTaskSelectionView.swift  # 侧栏
│   └── MindMapAboutView.swift / MindMapManualView.swift        # 关于页 / 手册
└── Observers/MindMapProjectObserver.swift # 监听当前项目切换
```

### 行为要点

- 插件 ID `com.coffic.lumi.plugin.mind-map`（沿用旧版身份，便于启用状态延续），`order = 81`，策略 `disabledByDefault`。
- 导图存放在当前项目 `.lumi/mind-map` 下。
- 画布手势采用**基线累加**策略（`CanvasGestureTransform`）：连续拖拽 / 缩放基于上一次手势的基线增量，
  避免第二次手势跳变；缩放钳制在 0.3–3.0。
- 移动节点时会用 `wouldCreateCycle` 阻止成环。
- 删除最后一张导图后隐藏 Rail；Agent 新建首张图后 Rail 重新出现。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginMindMapDesigner"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginMindMapDesigner"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` / `PluginMetadata` / `KernelCoreContainer` 内核契约 |
| `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolArgument` |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderProject` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` / `ProviderSkill` |
| `ProviderToolManager` | Agent 工具注册与撤回 |
| `LumiUI` | 设计系统组件 |
| `LumiLocalizationKit` | 本地化文案（`Resources/Localizable.xcstrings`） |
| `LumiLoggingKit` | 日志（`SuperLog`） |

### 使用示例

```swift
import PluginMindMapDesigner

let store = MindMapStore.shared

// 新建一张双侧展开的导图
let map = store.createMindMap(
    title: "产品路线",
    rootText: "Lumi",
    direction: .bilateral,
    scope: .project
)

// 给根节点批量加子节点
let (updated, created) = try store.addChildNodes(
    mapId: map.id,
    parentId: map.root!.id,
    texts: ["对话", "画布", "插件"],
    color: "#2563eb",
    scope: .project
)

// 计算画布布局并导出为 Markdown 大纲
let result = MindMapLayoutEngine.layout(updated, config: .default)
for (nodeID, layout) in result.nodes { print(nodeID, layout.center, layout.size) }

let markdown = MindMapMarkdownCodec.encode(updated)
try MindMapFileExporter.write(updated, format: .markdown, to: URL(fileURLWithPath: "/tmp/map.md"))
```

## Testing

From this package directory:

```sh
swift test
```

# PluginStoryWriter

两栏式故事创作工作区：左侧是故事与章节大纲，右侧是编辑器；配合专用对话区提供 AI 辅助。

- **左栏（Rail 标签页）**：故事选择下拉 + 章节 / 人物树
- **右栏（ActivityBar 视图容器）**：选中节点的编辑器（章节 Markdown / 故事元信息）
- **AI 辅助**：通过独立的 ChatSection 流程（单独配置）
- **持久化**：自管理的 JSON，位于 `~/Library/Application Support/.../StoryWriter/`

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginStoryWriter`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `StoryWriterPlugin` | 插件主体（`SuperPlugin` + `PluginDataMigrating`）。注册 ActivityBar 入口、Rail 大纲标签页、Agent 工具与文档条目 |
| `StoryStore` | 持久化存储（`actor`）：故事、章节、人物的读写，以及 Markdown 导入 / 导出 |
| `StoryWriting` | 存储抽象协议（`loadAllStories` / `createStory` / `createChapter` / `importMarkdownAsChapter` / `exportStoryAsMarkdown` 等），供测试注入桩实现 |
| `StoryWriterViewModel` | 视图模型：用 `@Published` 属性桥接 `StoryStore`（actor）与 SwiftUI 视图，负责选中、增删改与重载 |
| `Story` | 故事（顶层容器）：标题、梗概、章节 ID 列表、人物 ID 列表、创建 / 更新时间 |
| `Chapter` | 章节：标题、正文、状态、目标字数；`wordCount` 由正文同步派生 |
| `Character` | 人物卡：姓名、定位、性格、备注 |
| `ChapterStatus` | 章节状态：`draft` / `inProgress` / `done`，对外工具契约使用 `draft` / `in_progress` / `done` 令牌 |
| `StoryWriterNodeKind` | 大纲树节点类型：`story` / `chapter` / `character` |
| `StoryWriterChangeObserver` / `StoryWriterChangeCenter` | 变更通知：Agent 工具改动数据后通知界面重载 |
| `RuntimeBridge` | 运行时桥：持有当前 ViewModel 与对话输入 Provider |

### 能力要点

- **存储布局**：插件数据目录下按故事分目录：
  `stories/{storyID}/story.json`、`chapters/{chapterID}.json`、`characters/{characterID}.json`；
  JSON 使用 ISO-8601 日期、缩进且键排序输出。
- **字数为派生数据**：`Chapter.wordCount` 统计非空白字符（对中文友好），
  与正文同步维护、读取为 O(1)，且不参与编码（解码后重新计算）。
- **状态令牌解耦**：对外工具契约用 `in_progress`，持久化用 `inProgress`；
  `ChapterStatus(token:)` 同时接受两种写法，保证工具读写可无损往返。
- **Agent 工具（12 个）**：
  `list_stories`、`get_story`、`create_story`、`update_story`、`delete_story`、
  `list_chapters`、`get_chapter`、`create_chapter`、`update_chapter`、`delete_chapter`、
  `import_markdown_as_chapter`、`export_story_as_markdown`。
  风险等级从 `.safe`（读取）到 `.medium`（删除 / 更新）分级。
- **工具与界面联动**：工具侧写盘后通过 `StoryWriterChangeCenter` 通知，
  界面侧 `StoryWriterChangeObserver` 重新从磁盘加载。
- **导入 / 导出**：可把 Markdown 正文导入为章节，也可把整个故事导出为 Markdown。
- **界面**：Rail 标签页展示大纲树，内容区是 `StoryEditorView` / `ChapterEditorView`；
  编辑器采用草稿 + 持久化两段式（`StoryEditorDraft`），避免每次按键都写盘。
- **旧数据迁移**：实现 `PluginDataMigrating`，`legacyDataDirectoryNames = ["StoryWriter"]`。

## 目录结构

```
Sources/PluginStoryWriter/
├── StoryWriterPlugin.swift            # 插件主体 + 12 个 Agent 工具实现
├── Models/
│   ├── Story.swift                    # 故事模型
│   ├── Chapter.swift                  # 章节模型与字数统计
│   ├── Character.swift                # 人物模型
│   └── StoryWriterNodeKind.swift      # 节点类型与章节状态
├── Observers/
│   └── StoryWriterChangeObserver.swift # 变更通知与界面重载
├── Persistence/
│   ├── StoryStore.swift               # actor 存储实现
│   └── StoryWriting.swift             # 存储抽象协议
├── Services/
│   ├── RuntimeBridge.swift            # ViewModel / 对话输入桥接
│   └── PluginLocalization.swift
├── ViewModels/
│   └── StoryWriterViewModel.swift     # 视图模型
└── Views/
    ├── StoryWriterView.swift          # 主视图
    ├── StoryOutlineView.swift         # 大纲树
    ├── StoryEditorView.swift          # 故事编辑
    ├── ChapterEditorView.swift        # 章节编辑
    ├── StoryEditorDraft.swift         # 编辑草稿
    ├── StoryWriterAboutView.swift
    └── StoryWriterManualView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `KitAgentTool` | `SuperAgentTool` 协议与工具执行上下文 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderContentView` / `ProviderConversationInput` / `ProviderChatSection` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` |
| `LumiProviderToolManager` | `ProviderToolManager`：Agent 工具注册表 |

```swift
dependencies: [
    .package(path: "../PluginStoryWriter"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginStoryWriter"]),
]
```

### 使用示例

```swift
import PluginStoryWriter
import KitAgentTool

// 插件在宿主中注册（onBoot 时自动注册 12 个故事工具）
let plugin = StoryWriterPlugin()
kernel.registerPlugin(plugin)

// 直接使用存储层
let store = StoryStore(pluginDirectory: pluginDirectory)
let story = try await store.createStory(title: "第一幕")
if let chapter = try await store.createChapter(storyID: story.id, title: "楔子") {
    print("章节字数:", chapter.wordCount)
}
let markdown = await store.exportStoryAsMarkdown(storyID: story.id)
```

## Testing

From this package directory:

```sh
swift test
```

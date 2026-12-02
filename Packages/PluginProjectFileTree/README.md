# PluginProjectFileTree

项目文件树插件：在 Rail 侧边栏贡献「Explorer」标签，基于 `NSCollectionView` 提供
文件浏览、Git 状态徽标、拖放移动、新建 / 重命名 / 删除与 Swift Package 依赖展示。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginProjectFileTree`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ProjectFileTreePlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`）：装配 Rail 标签、ViewModel、观察者 |
| `ProjectFileTreeViewModel` | 文件树状态：当前项目、节点列表、选中项 |
| `TreeView` | SwiftUI 外壳：把 `NSView` 桥接的文件树嵌入 Rail |
| `FileTreeCollectionViewController` | AppKit 侧控制器：基于 `NSCollectionView` 的文件树 |
| `FileTreeDiffableDataSource` | Diffable 数据源：节点 → section/item 映射 |
| `FileTreeNodeCell` / `PackageDependencyNodeCell` | 单元格：文件行与依赖包行 |
| `FileTreeNodeItem` / `FileTreeIconMetadata` | 节点模型：URL、深度、展开态、图标元信息、Git 相对路径 |
| `FileTreeFacade` | 无状态文件逻辑的薄包装：图标、显示名、过滤排序、修改日期 |
| `FileTreeActions` | 交互动作：新建 / 重命名 / 删除的提示与输入校验 |
| `FileTreeDropProcessor` | 拖放处理纯函数：判定 + 移动 + 收集副作用 |
| `FileTreeSettings` | 展开状态与最近项目路径的本地持久化（`settings.plist`） |
| `GitStatusProvider` | Git 状态采集：调用系统 `git` 命令解析 porcelain 输出 |
| `GitStatus` / `GitStatusEntry` / `GitStatusSnapshot` | Git 状态模型与优先级规则 |
| `PackageDependencyResolver` / `PackageResolved` / `XcodePackageReferenceParser` | Swift Package 依赖解析（Xcode 工程与 SwiftPM 两种形态） |
| `PackageDependencyStore` | 依赖节点的可观察存储 |
| `RefreshCoordinator` | 刷新协调：合并多种刷新请求，避免重复全树刷新 |
| `SelectionState` | 多选状态 |
| `NoProjectView` | 未打开项目时的占位视图 |

### 行为要点

- **Git 状态优先级**：`conflicted > deleted > renamed > added/untracked > modified > staged`，
  目录状态由子项聚合得出（`computeDirectoryAggregate`）。
- **Git 状态基于系统 git 命令**，不引入 LibGit2Swift 依赖。
- **拖放去环**：`PathFormatter.topLevelURLs(from:)` 过滤掉嵌套子项，
  避免把目录拖入自身子目录形成死循环。
- **拖放失败容错**：单个 source 移动失败不阻断其余 source，
  但失败项必须记入 `failedSources`，调用方不能把部分完成当作整体成功。
- **精准 reload**：拖放后只 reload 受影响的父目录，而不是全树 `fullRefresh`。
- **能力收窄**：ViewModel 依赖 `FileSystemReading` / `ExpandedPathStoring` 等协议，
  便于替换实现进行测试。

### 目录结构

```text
Sources/PluginProjectFileTree/
├── ProjectFileTreePlugin.swift   # 插件入口：SuperPlugin 装配
├── FileTreeContext.swift         # 共享上下文
├── FileTreeV2PluginBootstrap.swift
├── Models/                       # 节点、集合项、依赖、路径格式化、选中状态
├── Observers/                    # 文件树 / 项目 / 外观观察者
├── Services/                     # 文件树动作、数据源、拖放、设置、Git、依赖解析、刷新协调
├── ViewModels/
│   └── ProjectFileTreeViewModel.swift
└── Views/                        # TreeView、CollectionView 控制器、单元格、桥接视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginProjectFileTree"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginProjectFileTree"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderRailView`（Explorer 标签）、`ProviderRootView`、
  `ProviderProject`（当前项目）、`ProviderStorage`（插件数据目录）、
  `ProviderConversationInput`（把文件发送到对话）、`ProviderToast`（提示）。
- `KitFileSystem`（本地路径依赖）：文件系统读取、目录监听与存储基础设施。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginProjectFileTree

// 宿主装配
kernel.registerPlugin(ProjectFileTreePlugin())

// 解析项目的 Swift Package 依赖（供文件树展示）
let dependencies = PackageDependencyResolver.resolve(
    projectRootURL: URL(fileURLWithPath: "/path/to/project")
)
for dep in dependencies {
    print(dep.displayName, dep.status)
}
```

## Testing

From this package directory:

```sh
swift test
```

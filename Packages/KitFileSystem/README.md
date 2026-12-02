# KitFileSystem

Lumi 的文件系统 Kit 包：把「项目文件树」与「Agent 工作区文件操作」两套能力收敛到同一处，
供文件树 UI、代码工具、终端类插件共同复用。

- 文件树侧：`FileTreeService`（无状态目录读取/排序）、`FileTreeWatcher`（目录变化监听）、
  `FileTreeStore`（展开状态与最近项目路径持久化）。
- 工作区侧：`WorkspaceFileReader` / `WorkspaceFileWriter` / `WorkspaceFileEditor` /
  `WorkspaceDirectoryLister` / `WorkspacePathResolver`，服务于 `read_file`、`write_file`、
  `edit_file`、列目录等工具能力。

## Package

- Product: `KitFileSystem`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 文件树（Tree）

| 类型 | 职责 |
| --- | --- |
| `FileTreeService` | 无状态静态服务：`loadContents(of:hiddenNames:)`、`filterAndSortContents(...)`、`isDirectory(_:)`、`iconSFSymbol(for:)`、`displayName(for:)`、`modificationDate(for:)`、`formatDate(_:)` |
| `FileTreeWatcher` | 基于 `DispatchSource` 的目录变化监听：`startWatching(url:)` / `stopWatching(url:)` / `stopAll()` / `updateWatchedDirectories(_:)` / `watchCount` |
| `FileTreeStore` | plist 持久化：`set(_:forKey:)`、`object(forKey:)`、`expandedPaths(for:)`、`setExpandedPaths(_:for:)`、`addExpandedPath(_:for:)`、`removeExpandedPath(_:for:)`、`setLastProjectPath(_:)`、`lastProjectPath()`、`flushDirtyCache()` |
| `FileTreeKitLocalization` | 本地化取值入口 |

### 工作区文件（Workspace）

| 类型 | 职责 |
| --- | --- |
| `WorkspaceFileReader` | 读取文件：`read(path:)` → `WorkspaceFileReadResult`；支持文本、图片、非 UTF-8 三种结果 |
| `WorkspaceFileWriter` | 写文件：`write(path:content:)`，自动建目录、原子写入 |
| `WorkspaceFileEditor` | 精确字符串替换编辑：`edit(filePath:oldString:newString:replaceAll:conversationID:readState:)` → `WorkspaceFileEditOutcome` |
| `WorkspaceReadFileState` / `WorkspaceReadFileSnapshot` | 会话级「已读取文件」状态，支撑乐观并发控制 |
| `WorkspaceDirectoryLister` | 列目录：`list(path:recursive:)` → `WorkspaceDirectoryListing` |
| `WorkspacePathResolver` | 路径解析：`fileURL(from:)`，支持绝对路径、`file://` URL 与 `~` 展开 |
| `WorkspaceFileError` | 统一的文件操作错误类型 |
| `WorkspaceFileKitLocalization` | 本地化取值入口 |

### 行为要点

- `FileTreeService.loadContents` 用 `skipsSubdirectoryDescendants` 避免递归遍历子目录，
  并预取 `isDirectoryKey` 资源值，把排序的额外 I/O 降为 O(1) 查询。
- 默认隐藏项只有 `.DS_Store` 与 `.git`（`defaultHiddenNames`），其余 dotfile 照常显示。
- `FileTreeWatcher` 只监听显式登记的目录集合，事件立即向上抛出，由上层合并高频刷新。
- `FileTreeStore` 的展开状态变更走「内存缓存 + 防抖落盘」，`flushDirtyCache()` 用于退出前强制落盘。
- `WorkspaceFileEditor` 支持弯引号/直引号归一化匹配，并按文件既有风格回写引号与换行符；
  匹配片段同时含两种引号时保留替换文本原样，避免破坏代码字符串定界符。
- `WorkspaceFileEditor.maxFileSizeBytes`（1GB）限制单文件整体读入，避免 OOM。
- 文件不存在时会给出「Did you mean X?」的近似文件名建议（基于归一化编辑距离）。
- `WorkspaceDirectoryLister` 递归列目录默认上限 500 项，超出时标记 `truncated`。

### 目录结构

```
Sources/KitFileSystem/
├── Tree/
│   ├── FileTreeService.swift     # 无状态目录读取 / 过滤 / 排序
│   ├── FileTreeWatcher.swift     # DispatchSource 目录监听
│   ├── FileTreeStore.swift       # 展开状态与最近项目路径持久化
│   └── FileTreeKitLocalization.swift
└── Workspace/
    ├── WorkspaceFileReader.swift      # 读取（文本 / 图片 / 非 UTF-8）
    ├── WorkspaceFileWriter.swift      # 写入
    ├── WorkspaceFileEditor.swift      # 精确替换编辑 + 乐观并发控制
    ├── WorkspaceDirectoryLister.swift # 列目录
    ├── WorkspacePathResolver.swift    # 路径解析
    ├── WorkspaceFileError.swift       # 错误类型
    └── WorkspaceFileKitLocalization.swift
```

## 依赖与集成

- `LumiLogging` → `LumiLoggingKit`：文件树侧的日志（`SuperLog`）。
- `LumiLocalization` → `LumiLocalizationKit`：本地化文案。

```swift
dependencies: [
    .package(path: "../KitFileSystem"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitFileSystem"]),
]
```

### 使用示例

```swift
import KitFileSystem

// 列目录
let lister = WorkspaceDirectoryLister()
let listing = try lister.list(path: "~/Projects/demo", recursive: true)
print(listing.output, listing.itemCount, listing.truncated)

// 读取文件
let reader = WorkspaceFileReader()
switch try reader.read(path: "~/Projects/demo/README.md") {
case .text(let content, let path, let truncated):
    print(path, truncated, content.prefix(80))
case .image(let data, let mimeType, _):
    print("image \(mimeType) \(data.count) bytes")
case .nonUTF8(let path, _):
    print("非 UTF-8 文件：\(path)")
}

// 精确替换编辑（带乐观并发控制）
let readState = WorkspaceReadFileState()
let editor = WorkspaceFileEditor()
let outcome = try editor.edit(
    filePath: "~/Projects/demo/README.md",
    oldString: "TODO",
    newString: "DONE",
    conversationID: conversationID,
    readState: readState
)
print(outcome)

// 文件树变化监听
let watcher = FileTreeWatcher { url in print("目录变化：\(url.path)") }
watcher.startWatching(url: URL(fileURLWithPath: "~/Projects/demo"))
```

## Testing

From this package directory:

```sh
swift test
```

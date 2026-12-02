# PluginDockerManager

Docker 镜像管理插件：浏览、拉取、删除、检查、打标签、导入导出与漏洞扫描本机 Docker 镜像。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDockerManager`（target `DockerManagerPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`DockerManagerPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.docker-manager"` |
| `order` | `50` |
| `metadata` | Docker 管理插件元信息 |
| `onRegister(kernel:)` | 注册「关于」与「手册」文档条目 |
| `onBoot(kernel:)` | 创建 ViewModel，注册活动栏项；激活时切换到镜像列表视图并隐藏侧边栏与内容头 |
| `onShutdown(kernel:)` | 撤回活动栏项与工具栏项，并 `cancelAllOperations()` 取消所有在途 docker / trivy 操作 |
| `onUnregister(kernel:)` | 撤回文档条目 |

### 模型

| 类型 | 说明 |
|------|------|
| `DockerError` | 错误类型：`commandFailed` / `parsingFailed` / `dockerNotFound` / `outputTruncated` |
| `DockerImage` | 镜像模型（imageID、repository、tag、创建时间、大小、digest），`id` 按「imageID + repository + tag」唯一，支持多标签共享同一 imageID |
| `DockerImage.sizeBytes` / `DockerImage.parseSizeBytes(_:)` | 人类可读大小（`1.2GB`）→ 字节数解析 |
| `DockerImageHistory` | `docker history` 单条记录（创建时间、命令、大小、注释） |
| `DockerInspect` | `docker inspect` 结果（Id、RepoTags、架构、系统、大小、Config） |
| `DockerConfig` | 镜像配置（Env、Cmd、Entrypoint、WorkingDir、Image） |

### 服务层

| 类型 | 说明 |
|------|------|
| `DockerService` | `actor`，Docker 操作的唯一入口：`listImages` / `removeImage` / `pullImage` / `inspectImage` / `getImageHistory` / `tagImage` / `exportImage` / `loadImage` / `scanImage` |
| `DockerKit` | 插件命名空间与日志（`Logger(subsystem: "com.coffic.lumi", category: "plugin.docker")`） |

`DockerService` 启动时按 `/usr/local/bin/docker`、`/opt/homebrew/bin/docker`、`/usr/bin/docker` 顺序探测 docker 可执行文件，
找不到时抛 `DockerError.dockerNotFound`。

### ViewModel

`DockerManagerViewModel` 通过 `DockerManagerServicing` 协议（`listImages` / `removeImage` / `pullImage` / `inspectImage` /
`getImageHistory` / `tagImage` / `exportImage` / `loadImage` / `scanImage`）依赖服务，便于注入 mock。

| 状态 | 说明 |
|------|------|
| `images` / `filteredImages` | 全量镜像与按关键字过滤后的镜像 |
| `selectedImage` / `selectedImageDetail` / `selectedImageHistory` | 当前选中镜像、检视详情与历史 |
| `scanResult` | 漏洞扫描报告 |
| `isLoading` / `errorMessage` | 加载态与错误提示 |
| `searchText` / `sortOption` / `sortDescending` | 搜索与排序（按创建时间、大小等） |

另有 `runOwnedOperation` 包裹每个异步操作，操作被取消时不会把迟到结果写回 UI。

### 视图

| 视图 | 说明 |
|------|------|
| `DockerImagesView` | 镜像列表主视图（含详情、历史、扫描结果） |
| `DockerManagerAboutView` | 关于页（镜像管理 + 命令清单） |
| `DockerManagerManualView` | 说明书（编号章节 / 步骤 / 线框示意图） |

### 能力要点

- **命令结果不截断**：`docker images` / `history` / trivy 报告可能远超默认 64KiB，
  因此捕获上限放宽到 16MiB；非零退出抛 `commandFailed`，输出被截断抛 `outputTruncated`，
  绝不把 `KitShell` 保留的尾部当成完整列表。
- **引用校验**：拉取与打标签前校验镜像引用（`normalizedReference` / `isValidReference`），
  拒绝含非法字符的输入。
- **取消可传播**：所有 docker / trivy 操作经 `KitShell` 执行，取消会传播到子进程并终止进程树；
  插件停用时 `cancelAllOperations()` 取消在途操作。
- **列表身份正确**：镜像按「imageID + repository + tag」唯一，避免多标签镜像在 SwiftUI List 中行 diffing 错乱。

### 目录结构

```
Sources/PluginDockerManager/
├── DockerManagerPlugin.swift      # 插件入口（组装层）
├── Models/DockerModels.swift      # 镜像 / 历史 / 检视模型与错误类型
├── Services/
│   ├── DockerService.swift        # docker 命令执行与输出解释
│   └── PluginLocalization.swift   # 本地化
├── ViewModels/DockerManagerViewModel.swift # 列表状态、搜索排序、异步操作取消
└── Views/
    ├── DockerImagesView.swift
    ├── DockerManagerAboutView.swift
    └── DockerManagerManualView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` | 活动栏、工具栏、内容视图、文档页与侧边栏 |
| `KitShell` | 执行 `docker` / `trivy` 命令并处理超时、取消与输出上限 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` | UI 组件、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginDockerManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDockerManager"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginDockerManager

// 注册插件
let plugin = DockerManagerPlugin()
kernel.registerPlugin(plugin)

// 直接使用服务层列出镜像
let service = DockerService.shared
let images = try await service.listImages()
for image in images {
    print("\(image.repository):\(image.tag)  \(image.size)")
}
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖输出截断处理、镜像引用校验、命令结果解析与 ViewModel 的搜索排序行为。

# PluginRegistryManager

包管理器镜像源管理插件：查看并切换 npm / yarn / pnpm / Docker / pip / Go 的当前镜像源。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginRegistryManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `RegistryManagerPlugin` | 插件主体（`SuperPlugin`）。注册 ActivityBar 入口、工具栏标题项与 About / Manual 文档条目 |
| `RegistryService` | 镜像源服务（`actor`）。通过 shell 查询与写入各包管理器的镜像源配置 |
| `RegistryManagerServicing` | 服务抽象协议（`getCurrentRegistry(for:)` / `setRegistry(for:url:)`），供测试注入桩实现 |
| `RegistryManagerViewModel` | 视图模型：按类型维护当前镜像源、加载态、错误与 toast，内置常用镜像源预设 |
| `RegistryType` | 镜像源类型：`npm` / `yarn` / `pnpm` / `docker` / `pip` / `go` |
| `RegistrySource` | 预设镜像源条目：名称、URL、所属类型 |
| `RegistryStatus` | 查询状态：当前镜像源、是否检查中、错误信息 |
| `RegistryServiceError` | 错误类型：`dockerDaemonConfigUnreadable`、`pipUnavailable`、`commandFailed` |
| `RegistryManagerView` / `RegistryCard` | 主界面与单个镜像源卡片 |

### 能力要点

- **覆盖 6 类工具链**：npm / yarn / pnpm 使用各自的 `config set registry`；
  Docker 直接读写 `~/.docker/daemon.json` 的 `registry-mirrors`；
  pip 使用 `config set global.index-url`；Go 使用 `go env -w GOPROXY=`。
- **login shell 执行**：命令通过 `/bin/zsh -l -c` 执行以加载用户 profile，
  并显式补齐 `PATH`（Homebrew、cargo、go bin 等）。
- **配置值提取**：login shell 的 profile 可能往 stdout 打印启动文本，
  因此有效配置取「最后一行非空内容」。
- **退出码即失败**：命令非零退出即视为未生效（stdout 有内容也不算成功），
  抛出携带命令、退出码与输出的 `commandFailed`。
- **pip 入口探测**：按 `pip` → `pip3` → `python3 -m pip` 的顺序探测可用入口，
  全都不可用才报 `pipUnavailable`；`global.index-url` 未设置（退出码 1 + `No such key`）
  显示为 `Default (PyPI)` 而非失败。
- **Docker 写入安全**：已存在的 `daemon.json` 若无法读取或解析，直接抛错中止，
  绝不拿空配置覆盖用户原有设置；可解析时把 `registry-mirrors` 合并进去再原子写回。
- **并发与顺序**：同一类型的切换按顺序串行执行（后一次选择会等待前一次完成），
  用操作 ID 判定只有最新一次操作的结果可以写回界面。
- **提示**：切换成功后弹出 toast（Docker 会额外提示重启 Docker Desktop），3 秒后自动消失。

## 目录结构

```
Sources/PluginRegistryManager/
├── RegistryManagerPlugin.swift        # 插件主体：ActivityBar / Toolbar / Docs 注册
├── Models/
│   └── RegistryModel.swift            # RegistryType / RegistrySource / RegistryStatus
├── Services/
│   ├── RegistryService.swift          # 镜像源查询与写入（actor）
│   └── PluginLocalization.swift
├── ViewModels/
│   └── RegistryManagerViewModel.swift # 状态编排与镜像源预设
└── Views/
    ├── RegistryManagerView.swift      # 主界面
    ├── RegistryCardView.swift         # 镜像源卡片
    ├── RegistryManagerAboutView.swift
    └── RegistryManagerManualView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiProviders` | `ProviderActivityBar` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderToolbar` —— 界面挂载点 |

```swift
dependencies: [
    .package(path: "../PluginRegistryManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginRegistryManager"]),
]
```

### 使用示例

```swift
import PluginRegistryManager

// 插件在宿主中注册
let plugin = RegistryManagerPlugin()
kernel.registerPlugin(plugin)

// 直接使用服务查询 / 切换镜像源
let current = try await RegistryService.shared.getCurrentRegistry(for: .npm)
print("当前 npm 镜像源:", current)

try await RegistryService.shared.setRegistry(
    for: .npm,
    url: "https://registry.npmmirror.com/"
)
```

## Testing

From this package directory:

```sh
swift test
```

# PluginLLMProviderSettings

LLM 供应商设置插件：在设置界面里统一展示所有已注册的 LLM 供应商（云端 / 本地），提供 API Key 管理、模型切换、远程模型刷新、模型下载进度与自定义云端供应商的增删改。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **仓库状态**：本包的源码已随 `refactor(chat): move shared chat plugins to LumiChat` 迁移到 LumiChat 仓库的 `Modules/PluginLLMProviderSettings/`，本目录当前只保留依赖解析产物 `Package.resolved`。下述内容依据迁移前的实现整理。

## Package

- Product: `PluginLLMProviderSettings`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包提供 Lumi 的 **LLM 供应商设置页**：把 `LLMManaging` 里注册的全部供应商呈现出来，按 `isLocal` 区分云端与本地并合并成一个设置入口（页内用分段控件切换范围），同时托管用户自定义云端供应商的存储。

### 核心类型

| 类型 | 说明 |
|------|------|
| `LLMProviderSettingsPlugin` | 装配插件：创建并注册 `UserDefinedCloudProviderStore`、装配能力适配器与页面 ViewModel，向设置宿主注册入口 |
| `ProviderSettingsCapability` / `ProviderSettingsCapabilityAdapter` | 设置页所需的最小能力面：供应商列表、选中态、动态模型池、API Key 读写、远程刷新、自定义供应商增删 |
| `ModelDownloadCapability` | 本地模型下载能力的收窄协议 |
| `ProviderSettingsScopeViewModel` | 云端 / 本地两套页面 ViewModel 的组合与范围切换 |
| `ProviderSettingsPageViewModel` | 单个范围（云端或本地）的列表状态 |
| `ProviderDetailViewModel` | 单个供应商详情：API Key 保存 / 删除、模型选择、远程刷新 |
| `ProviderModelDownloadViewModel` / `ProviderModelDownloadObserver` | 下载状态与进度订阅 |
| `CustomCloudProviderForm` | 「添加 / 编辑云端供应商」表单的草稿状态与校验（名称必填、模型 ID 逐行解析、URL 合法性） |
| `CustomCloudProviderEditor` | 表单到 `UserDefinedCloudProviderConfiguration` 的转换 |
| `LocalDeviceInfo` | 本地模型所需的硬件概况：芯片、CPU 核数、统一内存、缓存卷剩余空间 |
| `ProviderSettingsAccessibility` | 无障碍标识支持 |

### 视图

| 视图 | 说明 |
|------|------|
| `ProviderSettingsPage` / `ProviderSettingsPageContent` | 设置页入口与内容布局 |
| `ProviderDetailView` | 供应商详情：API Key、模型选择、刷新入口 |
| `ProviderModelDownloadView` | 本地模型下载进度 |
| `CustomCloudProviderEditor` | 自定义云端供应商编辑表单 |
| `DeviceInfoSection` | 本机硬件信息区块 |

### 装配流程

`LLMProviderSettingsPlugin`（id `com.coffic.lumi.plugin.llm-provider-settings`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中：

1. 解析 `LLMManaging` 与 `SettingViewProviding`，任一缺失则记 error 并返回；
2. 创建 `UserDefinedCloudProviderStore`（落盘于 `pluginDataDirectory(for: id)/user-cloud-providers.json`），并把它注册为 Provider（`UserDefinedCloudProviderStoreProviding`）供其它插件共享自定义供应商数据；
3. 为每个支持下载的供应商（`LLMModelDownloadProviding`）创建下载 ViewModel 与观察者；
4. 创建能力适配器，分别构造云端与本地两套 `ProviderSettingsPageViewModel`，再用 `ProviderSettingsScopeViewModel` 合并；
5. 通过 `SettingViewProviding.addEntries(_:)` 注册设置入口。

`onShutdown` 中取消所有页面 ViewModel 与下载观察者。

### 目录结构

```text
Sources/PluginLLMProviderSettings/
├── LLMProviderSettingsPlugin.swift       # 装配插件
├── Capabilities/
│   ├── ProviderSettingsCapability.swift   # 设置页能力协议与适配器
│   └── ModelDownloadCapability.swift     # 模型下载能力协议
├── Models/
│   └── CustomCloudProviderForm.swift     # 自定义供应商表单与校验
├── Observers/
│   └── ProviderModelDownloadObserver.swift # 下载进度订阅
├── Support/
│   ├── LocalDeviceInfo.swift             # 芯片 / 内存 / 磁盘信息
│   ├── PluginLocalization.swift          # 本地化入口
│   └── ProviderSettingsAccessibility.swift
├── ViewModels/
│   ├── ProviderSettingsScopeViewModel.swift
│   ├── ProviderSettingsPageViewModel.swift
│   ├── ProviderDetailViewModel.swift
│   └── ProviderModelDownloadViewModel.swift
└── Views/
    ├── ProviderSettingsPage.swift
    ├── ProviderSettingsPageContent.swift
    ├── ProviderDetailView.swift
    ├── ProviderModelDownloadView.swift
    ├── CustomCloudProviderEditor.swift
    └── DeviceInfoSection.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderSettings"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderSettings"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging`、`UserDefinedCloudProviderStore` 等供应商管理能力 |
| `LumiProviders` → `ProviderStorage` | 插件数据目录（自定义供应商配置文件） |
| `LumiSettings` → `ProviderSettingView` | 设置条目注册（`SettingViewProviding`）与通用设置视图 |
| `LumiUI` | SwiftUI 组件与样式 |
| `LumiLocalization` → `LumiLocalizationKit` | 多语言文案 |
| `LumiKitLLM` → `KitLLM` | `LLMProviderInfo` / `LLMModelInfo`、`LLMProviderAPIFormat` 等类型 |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog` |

本包还打包了共享的 `../../Resources/Localizable.xcstrings` 资源。

### 使用示例

```swift
import KernelCore
import PluginLLMProviderSettings

// 注册插件：设置页入口随之出现在设置界面
kernel.registerPlugin(LLMProviderSettingsPlugin())

// 自定义云端供应商的存储被注册为 Provider，其它插件可共享
guard let providing = kernel.resolveProvider((any UserDefinedCloudProviderStoreProviding).self) else { return }
print(providing.store.configurations)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

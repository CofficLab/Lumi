# PluginXcodeBuild

Xcode 构建技能插件：演示「插件如何从自己的资源目录向 Agent 贡献 Skill」，
随包提供 `xcode-build` 技能，描述处理 Xcode 编译、签名与模拟器问题的规范流程。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginXcodeBuild`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `XcodeBuildPlugin` | 插件入口（`SuperPlugin`）：在 `onBoot` 解析 `SkillProviding` 并注入技能贡献者 |
| `XcodeBuildSkillContributor` | `SkillContributing` 实现：从 `Bundle.module` 的 `Skills/` 目录加载技能元数据 |

### 技能资源

技能以标准目录格式存放在插件自己的资源目录中，每个子目录一个技能：

```text
Resources/Skills/xcode-build/
├── metadata.json   # name / title / description / triggers / version
└── SKILL.md        # 技能正文（构建流程规范）
```

`metadata.json` 中的 `triggers`（`xcode`、`build`、`编译`、`签名`、`模拟器`）用于匹配任务意图。

### 行为要点

- **走 Provider 契约**：插件在 `onBoot` 解析内核的 `SkillProviding`（宿主预注册的
  `DefaultSkillProvider`）并 `addProvider` 注入，不直接操作技能注册表。
- **未装配时降级**：解析不到 `SkillProviding` 时打印警告并跳过，不阻塞插件启动。
- **幂等注入**：同一插件 ID 不会重复注册，已注册时直接跳过。
- **幂等撤回**：`onShutdown` 时按 provider ID 移除，避免插件卸载后残留技能。
- **目录必须用 `.copy` 保留结构**：`Package.swift` 中资源声明为
  `.copy("../../Resources/Skills")`，不能用 `.process`——后者可能扁平化或重命名资源，
  导致 `Bundle.module` 的目录遍历失败。
- **复用统一解析器**：通过 `SkillDirectoryLoader` 解析，与 `PluginSkill` 的内置目录、
  项目 `.lumi/skills/` 共用同一套目录约定。

### 目录结构

```text
Sources/PluginXcodeBuild/
├── XcodeBuildPlugin.swift          # 插件入口：注入与撤回技能贡献
└── XcodeBuildSkillContributor.swift # 技能贡献者：加载 Skills 目录
Resources/
└── Skills/
    └── xcode-build/
        ├── metadata.json
        └── SKILL.md
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginXcodeBuild"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginXcodeBuild"]),
]
```

宿主还需要在插件工厂中注册本插件：

```swift
// FactoryLumi 的 PluginFactory.makePlugins()
XcodeBuildPlugin()
```

依赖说明：

- `LumiProviders` → `ProviderSkill`：技能元数据的注册与撤回（`SkillProviding` / `SkillContributing`）。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。
- `LumiLoggingKit`：日志。

### 使用示例

```swift
import PluginXcodeBuild

// 宿主装配
kernel.registerPlugin(XcodeBuildPlugin())

// 也可以直接构造贡献者读取技能元数据
let contributor = XcodeBuildSkillContributor()
print(contributor.allSkills.map(\.name))
```

## Testing

From this package directory:

```sh
swift test
```

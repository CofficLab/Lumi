# LumiApp

Lumi 编辑器主应用入口。

壳（窗口场景、应用代理、状态栏宿主、启动失败页）来自共享包 `LumiFactory`，
本目录只保留 Lumi 与兄弟 App 的差异。

## 结构

| 文件 | 说明 |
|------|------|
| `LumiApp.swift` | SwiftUI 应用入口 + `LumiAssembly.makeManifest()`：用 `Factory.app("Lumi")` 链式装配整个 App（身份 / 存储 / 区块 / 插件 / 钩子） |
| `LumiPlugins.swift` | Lumi 的插件目录（唯一「装哪些插件」的声明） |
| `LumiExternalPaths.swift` | Finder 深链（`lumi://`）与外部路径分发 |
| `LumiLoadingBrandMark.swift` | 启动品牌标 |
| `LumiStatusBarView.swift` | 状态栏图标区的常驻小组件 |
| `Config/` | 应用配置 |
| `Assets.xcassets/` | 应用资源 |

## 依赖

- `LumiFactory` — 共享宿主壳、装配流水线与槽位区块桥
- `LumiProviders` — Provider 契约与默认实现
- `LumiUI` — UI 组件库

## 构建

```sh
open Lumi.xcodeproj
```

或通过命令行:

```sh
xcodebuild -project Lumi.xcodeproj -scheme LumiApp -destination 'platform=macOS' build
```

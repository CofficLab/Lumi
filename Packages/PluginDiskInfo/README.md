# PluginDiskInfo

Lumi 的磁盘信息插件：只读展示本机的卷容量、物理磁盘硬件信息与实时读写速率。

## 功能

- **实时磁盘 I/O**：聚合 `IOBlockStorageDriver` 的读写字节 / 操作计数，按秒差分得到
  读写速率与 IOPS，并绘制最近 60 个采样点的折线。
- **卷**：通过 `FileManager.mountedVolumeURLs` + `URLResourceValues` 读取容量、
  可用 / 可清除空间、文件系统、内外部、只读等属性；`statfs` 补全挂载设备与文件系统名。
- **硬件**：通过 IOKit 的 `IOBlockStorageDevice` 读取型号、厂商、序列号、固件、
  介质类型、接口与接口位置，并向下查找整盘 `IOMedia` 取 BSD 名与容量。

不依赖 `system_profiler` / `diskutil` 等命令行工具，不做任何清理或修改磁盘的操作。

## 装配

在 ActivityBar 增加「磁盘信息」入口（`internaldrive` 图标），激活后把主内容区
替换为 `DiskInfoView`；停用时恢复 Rail / 内容头。

插件默认启用（`enabledByDefault`），分类为 `system`，订单号 `260`。

## 目录

```
Sources/PluginDiskInfo/
├── DiskInfoPlugin.swift          # 插件入口（ActivityBar / ContentView 装配）
├── Models/DiskInfoModels.swift   # VolumeSnapshot / PhysicalDisk
├── Services/
│   ├── DiskInfoService.swift     # 卷扫描 + IOKit 物理磁盘
│   └── DiskIOReader.swift        # IOBlockStorageDriver 计数
├── ViewModels/DiskInfoViewModel.swift
├── Views/
│   ├── DiskInfoView.swift        # 主内容
│   ├── VolumeCardView.swift      # 卷卡片 + 容量环
│   ├── PhysicalDiskCard.swift    # 硬件卡片
│   └── DiskIOSparkline.swift     # 读写折线
└── Support/DiskInfoLocalization.swift
```

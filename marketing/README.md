# 营销素材

## README 插图

README 顶部的横幅同样用 HTML/CSS 复刻界面，再由无头 Chrome 截图：

- `src/readme/en.html`、`src/readme/zh.html` — 两种语言的页面（左侧文案、Mac 窗口）
- `src/shared/readme.css` — 横幅版式与 Mac 窗口样式；窗口界面复用 `src/shared/mac.js`
- `ReadmeImages/render.sh` — 渲染脚本，输出到仓库的 `docs/`：

| 文件 | 用于 |
| --- | --- |
| `docs/readme-preview-en.webp` | [README.md](../README.md) |
| `docs/readme-preview-zh.webp` | [README_zh.md](../README_zh.md) |

页面按 1400 × 700 的 CSS 画布排版，渲染时以 2 倍缩放截图为 2800 × 1400 的 PNG，再转码为 WebP（`cwebp -q 90`，缺失时回退 `sips`）。

```sh
cd marketing/ReadmeImages
./render.sh
```

依赖 Google Chrome。

## App Store 截图

海报源文件位于 `src/`（静态 HTML/CSS 复刻 Mac 界面），`AppStoreScreenshots/render.sh` 用无头 Chrome 将其截图为 App Store 宣传图。Mac 单平台，支持简体中文、繁体中文、日文、英文、西班牙文、德文、法文、葡萄牙文（巴西）、韩文九种语言，每种 6 张：

1. `01-workspace` 一体化工作区
2. `02-agent-coding` Agent 协助写代码
3. `03-developer-layout` 编辑器、搜索与终端
4. `04-system-tools` 系统与磁盘工具
5. `05-database-tools` 数据库查询
6. `06-model-settings` 模型与供应商设置

### 输出目录与尺寸

| 目录 | 平台 | 尺寸 | App Store Connect 槽位 |
| --- | --- | --- | --- |
| `mac-<lang>/` | Mac | 2880 × 1800 | Mac（16:10） |

`<lang>` 为 `hans`、`hant`、`ja`、`en`、`es`、`de`、`fr`、`pt`、`ko` 之一。

页面按 1440 × 900 的 CSS 画布排版，渲染时以 2 倍缩放输出 2880 × 1800。输出目录已加入 `.gitignore`，需要时本地渲染。

### 渲染

```sh
cd marketing/AppStoreScreenshots
./render.sh
```

依赖 Google Chrome。

### 源文件（`src/`）

- `src/hans/mac/` — 简体中文页面
- `src/hant/mac/` — 繁体中文页面
- `src/ja/mac/` — 日文页面
- `src/en/mac/` — 英文页面
- `src/es/mac/` — 西班牙文页面
- `src/de/mac/` — 德文页面
- `src/fr/mac/` — 法文页面
- `src/pt/mac/` — 葡萄牙文（巴西）页面
- `src/ko/mac/` — 韩文页面
- `src/shared/poster.css` — 各语言共用的海报样式
- `src/shared/mac.js` — Mac 界面的 HTML 模拟器；界面文案按语言存放在 `PACKS`（`hans` / `hant` / `ja` / `en` / `es` / `de` / `fr` / `pt` / `ko`），支持 workspace、agent、layout、system、database、settings 六种视图
- `src/assets/lumi-icon.png` — 应用图标（品牌行）

新增一张海报：在各语言的 `src/<lang>/mac/` 下添加同名 HTML，并把文件名加进 `render.sh` 的 `posters` 数组。

## App Store 元数据

`AppStoreMetadata/` 存放各语言的商店文案（名称、副标题、关键词、宣传文本、描述），九种语言各一份：[zh-Hans.md](AppStoreMetadata/zh-Hans.md)、[zh-Hant.md](AppStoreMetadata/zh-Hant.md)、[ja.md](AppStoreMetadata/ja.md)、[en.md](AppStoreMetadata/en.md)、[es.md](AppStoreMetadata/es.md)、[de.md](AppStoreMetadata/de.md)、[fr.md](AppStoreMetadata/fr.md)、[pt-BR.md](AppStoreMetadata/pt-BR.md)、[ko.md](AppStoreMetadata/ko.md)。

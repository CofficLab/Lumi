# KitDatabaseViewer

轻量、只读的 SQLite 数据库浏览与查询界面（纯 SwiftUI + 系统 `SQLite3`），供 Lumi 体系内的宿主 App 直接嵌入编辑器或窗口。

> **边界规则：本 Kit 包不依赖任何插件包（`Plugin*`）。**
>
> 跨插件文件视图挂载通过 `ProviderEditor` 的 `EditorFileSurfaceRegistry` 契约完成，
> 由宿主装配薄包装插件（`PluginDatabasePreview`）把 `DatabaseViewerView` 接入编辑器区域。

## Package

- Product / Target: `KitDatabaseViewer`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0
- 依赖：`LumiLocalization`（`LumiLocalizationKit`）、系统 `SQLite3`
- 远端仓库规划名：`LumiKitDatabaseViewer`（产品/target 名保持 `KitDatabaseViewer`）
- 主仓库（canonical）位于 Lumi `Packages/KitDatabaseViewer`，其他仓库本地包副本通过同步维护

## 功能

- **表与视图侧边栏**：表在前、视图在后，支持名称过滤、`sqlite_*` 系统表开关。
- **数据网格（Data）**：列类型副标题、主键标识、点击表头三态排序（升序 → 降序 → 默认）、
  分页（50 / 100 / 500 / 1000 行/页）、按 `LIKE` 字面转义的全列过滤（`%`、`_` 不当通配符）。
- **单元格检查与导出**：底部栏查看/复制完整值（NULL / 文本 / 十六进制预览 BLOB）；
  右键菜单支持 Copy Cell Value、Copy Row as CSV / TSV / JSON。
- **表结构（Schema）**：列（类型、PK、NOT NULL、默认值）、外键（含 ON DELETE / ON UPDATE）、
  索引（含 UNIQUE）与完整 DDL，支持一键复制 DDL。
- **只读 SQL 控制台（SQL）**：`⌘↵` 运行，内置只读示例，显示行数/截断提示/耗时，
  结果表格同样支持选中检查与 CSV/TSV/JSON 复制。
- **外部写入感知**：视图存活期间轮询文件大小/mtime 签名，数据库被外部写入或结构变更后静默刷新。
- **三语本地化**：通过 `LumiLocalization` 提供 English、`zh-Hans`、`zh-Hant`（`.xcstrings` 目录）。

## 只读与资源安全

- 打开标志 `SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX`，并执行 `PRAGMA query_only = ON`。
- 打开前校验文件存在与 16 字节 SQLite 文件头（空文件视为新建空库头例外），绝不创建新文件，拒绝非 SQLite 文件。
- `runQuery` 支持多语句逐条 `sqlite3_prepare_v2` 校验：
  - `sqlite3_stmt_readonly == 0` 拒绝一切写语句（INSERT/UPDATE/DELETE/DDL/PRAGMA 写等）；
  - 词法前缀检查跳过注释/分号后拦截 `BEGIN`/`COMMIT`/`ROLLBACK`/`SAVEPOINT`/`ATTACH`/`DETACH`/`VACUUM`/`REINDEX`/`ANALYZE` 等关键字；
  - `PRAGMA` 采用白名单只读项（如 `table_info`、`index_list`、`foreign_key_list`、`integrity_check`），禁止 `=` 赋值；
  - `SQLITE_READONLY` 错误码统一映射为 `SQLiteDatabaseError.writeNotAllowed`。
- 每条语句设置 progress handler 预算（默认 20M 指令周期），超限触发 `SQLITE_INTERRUPT`，映射为 `.queryTooLargeOrInterrupted`，`defer` 移除 handler 不影响后续查询；结果行数受 `maxRows` 上限保护并给出 `wasTruncated`。

## 架构与并发约定

```text
Sources/KitDatabaseViewer/
├── Engine/
│   ├── DatabaseReading.swift      # DatabaseSessionReading / DatabaseReading 抽象 + SQLiteDatabaseReader
│   ├── SQLiteEngine.swift         # SQLiteDatabaseEngine actor（只读连接、查询预算、分页/Schema/DDL）
│   ├── SQLiteTypes.swift          # SQLiteValue / SQLitePage / SQLiteTableSchema / 错误模型
│   └── DatabaseRowExporter.swift  # CSV / TSV / JSON 序列化
├── ViewModels/
│   └── DatabaseViewerViewModel.swift  # @MainActor 状态机（代次 + 会话身份校验、计数器式 loading）
├── Views/
│   ├── DatabaseViewerView.swift       # 总装：侧边栏 + Data/Schema/SQL 分段切换
│   ├── DatabaseDataGridView.swift     # 可排序分页网格与右键导出
│   ├── DatabaseSchemaView.swift       # 结构检查器与 DDL
│   ├── DatabaseQueryView.swift        # SQL 编辑器与结果网格
│   └── DatabaseViewSupport.swift      # 配色、徽标、空态/错误态、单元格检查栏、剪贴板
└── DatabaseViewerLocalization.swift
```

- **引擎与 UI 解耦**：`DatabaseViewerViewModel` 只依赖 `DatabaseReading` 协议，测试可用 `MockDatabaseSession`/`MockDatabaseReader` 注入门闩（latch）模拟慢查询。
- **身份与代次双校验**：所有 `await` 后的写回（`do` 与 `catch` 分支均校验）必须满足会话引用一致（`self.session === session`）、文件代次一致、分页/结构/查询各自子代次一致、选中表名一致且任务未取消。
- **加载计数器**：`activeTableLoads` / `activeRowLoads` / `activeSchemaLoads` / `activeQueryRuns` 通过增减（或 `defer` 递减）维护，`isLoading*` 为派生计算属性，旧任务收尾不会误关新任务的转圈。
- **数值入口校验**：`defaultPageSize`、`maxQueryRows`、`SQLitePageRequest.offset/limit` 入口 Debug `assert` + Release `max/min` 钳制，分页偏移防溢出。
- **视图生命周期**：`DatabaseViewerView` 在 `.task(id: fileURL)` 中调用幂等的 `openIfNeeded(fileURL:)` 并启动 `runWatchLoop()`，在 `.onDisappear` 中 `close()` 释放 SQLite 句柄；切回时 `openIfNeeded` 检测到 `session == nil` 自动重开。

## 使用示例

```swift
import KitDatabaseViewer
import SwiftUI

struct ContentView: View {
    let dbURL = URL(fileURLWithPath: "/tmp/demo.sqlite")

    var body: some View {
        DatabaseViewerView(fileURL: dbURL)
            .frame(minWidth: 760, minHeight: 480)
    }
}
```

自定义读取器（例如测试或内存库）：

```swift
let vm = DatabaseViewerViewModel(reader: myReader, defaultPageSize: 100, maxQueryRows: 1000)
await vm.openAndWait(fileURL: url)
let result = try await vm.runQueryAndWait("SELECT * FROM users LIMIT 20")
```

## Testing

```sh
swift test
```

覆盖内容：
- 引擎层真实临时库测试（表/视图排序、Schema/FK/索引/DDL、分页边界、排序列白名单防注入、`%`/`_` 字面过滤、中文过滤、特殊表名转义、30 种写/事务/PRAGMA/ATTACH 拦截、只读 PRAGMA 放行、多语句与字符串内分号、截断边界、空查询、缺失/伪造文件不创建、外部写入可见、递归 CTE 预算中断后恢复、导出与本地化目录完整性）。
- ViewModel 层（真实库全流程交互与只读拒绝、损坏文件报错后恢复、5 组基于 `AsyncGate` 门闩的“旧请求晚到”并发回归——旧分页成功/失败、旧文件打开、旧查询成功/失败均不得覆盖新状态，取消时计数器平衡，`close` 后 `openIfNeeded` 重开）。

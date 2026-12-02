# PluginDatabaseManager

数据库管理插件：SQLite / MySQL / PostgreSQL / Redis 的连接管理、SQL 查询、结构自省、数据编辑，并提供 Agent 数据库工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDatabaseManager`（target `DatabaseManagerPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`DatabaseManagerPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.database-manager"` |
| `order` | `750` |
| `dependencies` | `["com.coffic.lumi.plugin.editor-host"]` |
| `metadata` | `category: .project`、`stage: .preview`、`policy: .disabledByDefault` |
| `railTabID` | `"com.coffic.lumi.plugin.database-manager.sidebar"` |
| `onRegister(kernel:)` | 注册「关于」与「手册」文档条目 |
| `onBoot(kernel:)` | 注入内嵌编辑器能力、安装 SQL 编辑器贡献、注册侧边栏 Tab 与活动栏项、注册外部文件打开处理器、注册 4 个 Agent 工具 |
| `onShutdown` / `onEnable` / `onDisable` / `onUnregister` | 撤回贡献项、连接清理与开关处理 |

### 驱动与连接层

| 类型 | 说明 |
|------|------|
| `DatabaseManagerCore` | `actor`，驱动注册与连接总管：注册 / 获取驱动、连接 / 断开、连接池获取、`withConnection`、探测、批量关闭 |
| `DatabaseDriver` | 驱动协议（按 `DatabaseType` 提供能力、连接工厂） |
| `DatabaseConnection` | 连接协议（查询、执行、事务等） |
| `DatabaseTransaction` | 事务协议 |
| `ConnectionPool` | `actor` 连接池，默认上限 5，支持 `acquire` / `release` / `shutdown` |
| `DatabaseType` | 数据库类型枚举（SQLite / MySQL / PostgreSQL / Redis） |
| `DatabaseConfig` | 连接配置（名称、类型、主机、端口、库名、用户名、密码、扩展选项） |
| `DatabaseError` | 统一错误类型 |
| `DatabaseValue` | 单元格值类型（null / integer / double / bool / string / blob 等） |
| `QueryResult` | 查询结果（列名、行、影响行数） |
| `DatabaseDriverBootstrap` | 注册内置驱动（`registerBuiltinsIfNeeded`） |
| `SQLiteDriver` / `MySQLDriver` / `PostgreSQLDriver` / `RedisDriver` | 四种内置驱动实现 |
| `RedisTransportSecurity` | TLS 与 Redis 传输安全配置 |

### 能力声明与对象模型

| 类型 | 说明 |
|------|------|
| `DatabaseCapabilities` | 各引擎能力声明（结构编辑、索引、外键、触发器、视图、SSL、SSH、EXPLAIN、事务、分页、多语句、多库多 schema、行编辑、默认查询上限、标识符引用字符），提供 `.sqlite` / `.mysql` / `.postgresql` / `.redis` preset |
| `ConnectionSSLOption` | SSL/TLS 模式枚举（语义对齐 PostgreSQL `sslmode`），存入 `DatabaseConfig.options["ssl"]` |
| `DatabaseObjectKind` | 可浏览对象类型（表 / 视图 / 索引 / 触发器 / 例程等），带 `sectionKey` 与 SF Symbol |
| `DatabaseObject` | 可浏览对象（id、kind、名称、库、schema、注释、行数） |
| `TableColumn` / `TableIndex` / `ForeignKey` / `TableTrigger` | 表的列 / 索引 / 外键 / 触发器定义 |
| `TableSchema` | 表结构快照（列、索引、外键、触发器等） |

### 自省与缓存

| 类型 | 说明 |
|------|------|
| `DatabaseIntrospector` | 自省协议：列数据库 / 列 schema / 列对象 / 描述表 / 取 DDL；UI 只依赖此协议，不感知 SQL 方言 |
| `SQLiteIntrospector` / `MySQLIntrospector` / `PostgreSQLIntrospector` | 基于 `sqlite_master` / `information_schema` / `pg_catalog` 的实现 |
| `EmptyIntrospector` | Redis 占位实现（无关系型结构，键浏览走 SCAN 路径） |
| `SchemaCacheService` | 按（连接、对象类型、库、schema）缓存 `DatabaseObject` 列表，避免侧边栏每次展开都打库；提供 `invalidate` / `invalidateAll` |

### SQL 解析与变更跟踪

| 类型 | 说明 |
|------|------|
| `SQLStatementParser` | 语句切分器：尊重单引号 / 双引号 / 反引号标识符、PostgreSQL 美元引用、行注释与可嵌套块注释；`split(_:)` 与 `stripLiteralsAndComments(_:)` |
| `StatementCountCache` | 「Run All (N)」语句计数的 memo 缓存，避免 SwiftUI body 每次求值重解析整段脚本 |
| `StatementExecution` | 多语句执行中的单条结果（SQL、结果、错误、耗时） |
| `TableChangeManager` | 表数据编辑的变更跟踪队列：单元格修改、行新增、行删除先在内存暂存，保存时按 DELETE → INSERT → UPDATE 在事务中执行，行以**主键值**定位；撤销/重做用快照式栈 |
| `sqlLiteral(for:dialect:)` / `parseEditedCellValue(_:columnType:)` | 单元格值与 SQL 字面量的双向转换，覆盖 SQLite / MySQL / PostgreSQL 三方言（含 BLOB 字面量与文本列原样保留规则） |
| `SchemaChangeManager` | 表结构变更暂存：加列 / 改名列 / 删列 / 加索引 / 删索引，产出待预览 SQL，并标记破坏性变更 |
| `NewTableColumnDraft` / `NewTableIndexDraft` / `PendingSchemaChange` / `SchemaChangeValidationError` | 结构变更草稿、待执行变更与校验错误 |

### 存储与 UI

| 类型 | 说明 |
|------|------|
| `DatabaseConnectionStore` | 连接配置持久化：配置本体（不含密码）存 `UserDefaults`，密码按连接 ID 存系统 Keychain，上次成功连接的配置 ID 单独记录以便自动重连 |
| `QueryHistoryStore` | 查询历史持久化：内存保留最近 500 条，写入 `UserDefaults`，按 (sql, configName, database) 去重；**绝不记录**含 `CREATE USER` / `ALTER USER` / `SET PASSWORD` 的敏感语句 |
| `QueryHistoryEntry` | 单条查询历史 |
| `DatabaseViewModel` | 主状态机：连接 / 断开、查询执行、多语句执行、历史读写、Redis 键浏览、侧边栏对象刷新、结构加载、结构变更 SQL 预览 |
| `DatabaseManagerV2Workspace` / `MainView` / `SidebarView` / `ConnectionsListView` / `DatabaseObjectTreeView` / `QueryResultView` / `TableDataView` / `QueryHistoryView` / `ChangePreviewSheet` / `SchemaChangePreviewSheet` / `AddSchemaColumnSheet` / `RenameSchemaColumnSheet` / `ConnectionFormView` / `EmbeddedCodeEditorView` | 工作区、侧边栏对象树、结果表、数据编辑、历史与结构变更预览等视图 |
| `AboutView` / `DatabaseManagerManualView` | 关于页与手册页 |

### Agent 工具

| 工具 | 说明 |
|------|------|
| `database_list_connections` | 列出可用的数据库连接（永不返回密码与密钥） |
| `database_describe_schema` | 描述表 / 列 / 关键样本，可按 schema 限定（PostgreSQL） |
| `database_query_readonly` | 执行只读 SQL；写操作与管理语句被拒绝 |
| `database_sample_table` | 采样表数据 |

支撑类型：`DatabaseAgentToolService`（`actor`，最大 1000 行、默认 100 行、单格最大 2000 字符）、`DatabaseAgentConnectionRegistry`（`actor`，维护 Agent 可访问的连接）、`DatabaseConnectionSummary` / `DatabaseQueryPayload` / `DatabaseAgentToolError`、`DatabaseV2ToolSupport`。

### 能力要点

- **能力驱动 UI**：`DatabaseCapabilities` 决定结构编辑、SSL、EXPLAIN、分页等入口是否可用，新增驱动只需提供一份 preset，视图里不再硬编码 `switch databaseType`。
- **凭据安全**：密码存系统 Keychain（`KitKeychain`），配置本体与查询历史都不落盘明文密码。
- **多语句安全**：语句切分尊重各方言的字面量与注释规则；只读判定由 `DatabaseViewModel.isReadStatement(_:type:)` 统一裁决。
- **编辑可回滚**：数据与结构变更都先暂存、再预览、后在事务中执行，撤销/重做为快照式。
- **SQL 语法高亮**：内置 TreeSitter SQL 语法（`TreeSitterSQL` target + `tree-sitter-sql` 资源），并向编辑器贡献 SQL 语言描述符。

### 目录结构

```
Sources/PluginDatabaseManager/
├── DatabaseManagerPlugin.swift        # 插件入口（组装层）
├── Agent/
│   ├── DatabaseAgentToolService.swift # Agent 工具服务与只读 SQL 校验
│   ├── DatabaseAgentV2Tools.swift     # 4 个 Agent 工具定义
│   └── DatabaseAgentConnectionRegistry.swift
├── Core/
│   ├── SQL/                           # 语句切分、计数缓存、执行结果
│   └── ChangeTracking/                # 表数据与表结构变更跟踪
├── Editor/
│   └── DatabaseSQLEditorPlugin.swift  # SQL 语言描述符与 TreeSitter 语法
├── Internal/                          # 协议、核心管理器、连接池、四种驱动、TLS
├── Managers/DatabaseManager.swift     # 内置驱动注册
├── Models/                            # 能力声明、对象模型、SSL 选项、历史条目
├── Services/                          # 连接存储、查询历史、结构缓存、结构自省
├── ViewModels/DatabaseViewModel.swift # 主状态机
├── Views/                             # 工作区 / 侧边栏 / 结果 / 编辑 / 设置等视图
└── TreeSitterSQL/                     # TreeSitter SQL C target
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` | 活动栏、工具栏、内容视图、文档页、侧边栏与插件数据目录 |
| `ProviderEditor` / `PluginCodeEditorHost` / `ProviderExternalFile` | 编辑器语言贡献、内嵌代码编辑器、外部文件打开（`.sqlite`） |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 Agent 数据库工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiKitKeychain` → `KitKeychain` | 密码存储 |
| `mysql-nio` / `postgres-nio` / `swift-nio` / `swift-nio-ssl` / `swift-log` | MySQL、PostgreSQL 客户端与 NIO/TLS 支撑 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginDatabaseManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDatabaseManager"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginDatabaseManager

// 注册插件
let plugin = DatabaseManagerPlugin()
kernel.registerPlugin(plugin)

// 直接使用连接核心
let core = DatabaseManagerCore.shared
await DatabaseDriverBootstrap.registerBuiltinsIfNeeded(on: core)

let config = DatabaseConfig(
    name: "local",
    type: .sqlite,
    host: nil,
    port: nil,
    database: "/tmp/demo.db",
    username: nil,
    password: nil,
    options: nil
)
let connection = try await core.connect(config: config)
let result = try await connection.query("SELECT name FROM sqlite_master WHERE type='table'", params: nil)
for row in result.rows {
    print(row)
}
await core.disconnect(configId: config.id)
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖 Agent 工具服务、凭据持久化、ViewModel 的连接与行数竞态、结构变更冲突、MySQL / PostgreSQL 零行解码、
SQL 语句切分、结构缓存连接切换、变更暂存幂等、Redis 传输安全等行为。

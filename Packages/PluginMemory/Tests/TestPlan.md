# TestPlan — PluginMemory

## 包概述

PluginMemory 的实现包，包含 12 个主要类型；当前测试覆盖 76 条用例。

平台: macOS 14+, iOS 17+
测试文件: 14 个，用例总数: 76

核心组件（源码目录）:
- `Models/`
- `Services/`
- `Support/`
- `Tools/`
- `Views/`
- `Capabilities/`
- `Extraction/`
- `Resident/`
- `Hooks/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `MemoryPlugin`
- `MemoryType`
- `MemoryFileStorage`
- `DeleteMemoryTool`
- `ListMemoriesTool`
- `MemoryToolSupport`
- `RecallMemoryTool`
- `SaveMemoryTool`
- `MemoryExtractionScheduler`
- `MemoryIndexRenderer`
- `MemoryResidentContext`
- `MemorySettingsView`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **综合**（7 条）：由 `saveAndLoad`、`saveUpdatesPreservesCreatedAt`、`listAndDelete` 等用例锁定；改动该模块时优先跑对应测试文件。
- **DeleteMemoryTool（不存在目标）**（3 条）：由 `deletingMissingMemoryThrows`、`secondDeleteOfSameIDThrows`、`storageDeleteMissingThrowsNotFound` 锁定。删除不存在的记忆必须抛出工具错误，不得返回 `Memory Deleted` 成功文案；存储层对缺失文件抛 `MemoryError.notFound`，重复删除同一 ID 第二次必须失败（**回归 #809**）。改动 `delete_memory` 或 `MemoryFileStorage.delete` 时优先跑对应测试文件。
- **MemoryID 路径穿越防护**（6 条）：由 `fileNameEncodesPathSeparators`、`saveTraversalIDGlobalStaysWithinRoot`、`backslashAndAbsoluteIDStayWithinRoot` 等用例锁定。`fileName(forID:)` 的允许字符集为 `alphanumerics ∪ {-_.}`，`/`、`\` 等一律百分号编码为单一路径分量；含 `../`、反斜杠、绝对路径或纯点号的 id 经 save/load/delete 后，文件标准化路径必须仍落在 Memory 根目录内，不得逃出（**回归 #198**）。改动 `fileName(forID:)`、`allowedIDCharacters` 或存储路径拼接时优先跑对应测试文件。
- **Project 路径碰撞防护**（2 条）：由 `distinctProjectPathsDoNotCollide`、`projectPathPercentLiteralDoesNotCollide` 锁定。`sanitizeProjectPath` 必须把 project 路径一一映射为目录名（允许字符 `alphanumerics ∪ {-_./}` 原样保留，其余按 UTF-8 百分号编码，`%` 自身编码为 `%25`）；`/tmp/a b` 与 `/tmp/a-b`、以及字面量 `/tmp/a%20b` 不得共用同一记忆目录，保存/召回/列出/删除互不影响（**回归 #197**）。改动 `sanitizeProjectPath` 或 `projectsDirectory(for:)` 时优先跑对应测试文件。
- **Frontmatter 解析**（3 条）：由 `descriptionWithDashesRoundTrips`、`contentWithHorizontalRuleRoundTrips`、`recallToolRestoresDescriptionWithDashes` 锁定。`MemoryFileStorage.parse` 只能把整行恰为 `---` 的行当作 frontmatter 结构分隔符；description 等字段值内部出现的 `---`（如 `alpha---beta`）不得被当作分隔符，否则描述被截断、正文混入 created/updated 行而无法还原（**回归 #528**）。改动 `parse` 或 frontmatter 序列化时优先跑对应测试文件。
- **Memory 列表过滤**（6 条）：由 `filtersByType`、`filtersByQueryAcrossFields`、`queryIsCaseInsensitive`、`typeAndQueryCombine`、`noFilterReturnsAllItems`、`noMatchReturnsEmpty` 锁定 `MemoryListFilter` 的类型/查询词过滤口径：查询词跨名称/描述/ID 匹配且大小写不敏感，类型与查询词可叠加，无过滤返回全部、无命中返回空。
- **Memory Tools Conversation Scope**（5 条）：由 `saveUsesConversationProject`、`recallUsesConversationProject`、`listUsesConversationProject`、`deleteUsesConversationProject`、`fallsBackToCurrentProjectWithoutContext` 锁定。save / recall / list / delete_memory 的项目域必须作用于工具调用所属会话绑定的项目（`context.conversationProjectPath()`），不得读/写/删 UI 当前打开项目的记忆；仅当缺少会话上下文（旧入口）时才回退到当前项目（**回归 #607**）。改动 `MemoryToolSupport.resolveProjectPath` 或四个工具的 Context 入口时优先跑对应测试文件。
- **RecallMemory 不可读存储**（4 条）：由 `loadThrowsOnInvalidUTF8`、`recallReportsStorageFailureNotNotFound`、`absentFileStillReportsNotFound`、`loadThrowsOnNoReadPermission` 锁定。`MemoryFileStorage.load` 只有文件确实不存在时才返回 nil；存在但读取/UTF-8 解码失败（权限、IO、非法字节）必须抛出 `MemoryError.storageUnavailable`，`recall_memory` 据此抛出区别于 not found 的工具失败，避免 Agent 把不可读记忆误判为不存在而重建/覆盖（**回归 #788**）。改动 `load` 或 `RecallMemoryTool` 读取路径时优先跑对应测试文件。
- **ListMemories 不可枚举目录**（5 条）：由 `listThrowsWhenDirectoryPathIsRegularFile`、`listToolThrowsWhenDirectoryUnreadable`、`emptyDirectoryStillReportsNoMemories`、`missingProjectDirectoryReturnsEmpty`、`listThrowsWhenDirectoryHasNoReadPermission` 锁定。`MemoryFileStorage.list` 只有目录确实不存在或成功枚举且为空时才返回空列表；目录存在但不可枚举（权限/IO，或路径被普通文件占位）必须抛出 `MemoryError.storageUnavailable`，`list_memories` 据此抛出工具失败，不得把文件系统错误伪装成「暂无保存的记忆」（**回归 #529**）。改动 `list` 或 `ListMemoriesTool` 时优先跑对应测试文件。
- **设置页跨项目记忆列表**（5 条）：由 `projectScopeNilPathListsAcrossProjectSubdirectories`、`projectScopeExplicitPathStaysSingleProject`、`deleteByFilePathRemovesProjectSubdirectoryMemory`、`deleteByFilePathRejectsOutsideRoot`、`projectPathDerivedFromFilePath` 锁定。未指定项目时项目域列表必须递归枚举各项目子目录（**#361**）；指定项目路径时只返回该目录；按列表返回的精确路径删除只能落在 Memory 根目录内；条目路径能还原所属项目路径，global 条目返回 nil。改动设置页列举/按路径删除逻辑时优先跑对应测试文件。
- **Memory Extraction Parsing**（9 条）：由 `parsesPlainJSONArray`、`parsesFencedJSON`、`parsesWrappedMemoriesObject`、`dropsInvalidEntries`、`dedupesByNormalizedName`、`capsAtFiveCandidates`、`routePrefersUtilityOverMain`、`routeFallsBackToMain`、`routeNilWhenNeither` 锁定。抽取输出支持裸 JSON 数组、```json 围栏、`{"memories":[...]}` 包装三种形态；非法类型、空名称、空正文必须丢弃；同批同名按大小写/空白归一去重；单次最多保留 5 条；路由优先 `recommendedUtilityModel`，缺失时回退主模型，二者皆无时返回 nil 不抽取（**#1321**，含 #1157 会话内路由约束）。改动 `MemoryCandidateParser` 或 `MemoryExtractionRoute` 时优先跑对应测试文件。
- **Memory Index Rendering**（5 条）：由 `returnsNilWhenEmpty`、`capsAt200Lines`、`truncatesToTokenBudget`、`lineUsesTypeAndDescription`、`skipsDescriptionWhenEmpty` 锁定。空列表不产生索引；整份索引总行数不超过 200 行（含标题、尾注与「还有 N 条」），超出时提示剩余条数；提供 token 预算时按约 4 字符/token 截断，标题与尾注的换行也计入；单行格式为 `- [type] Name — description`，描述为空时只显示名称（**#1321**）。改动 `MemoryIndexRenderer` 时优先跑对应测试文件。
- **Memory Extraction Scheduler**（8 条）：由 `completedTurnSavesExtractedMemories`、`rapidTurnsCoalesce`、`nonCompletedTurnsDoNotExtract`、`extractionFailureIsBoundedAndSwallowed`、`skipsWhenRequested`、`deduplicatesAgainstExistingMemories`、`routesToUtilityModel`、`nonSubstantiveTurnSkipsExtraction` 锁定。只有 completed 回合触发抽取；快速连续回合同一会话最多一个进行中任务，结束后补跑最新回合；失败/取消/挂起不抽取；抽取失败不传播且重试有上限；`skipNextExtraction` 只跳过下一次；同名记忆更新原条目而非新增；请求使用 utility 路由；无实质内容回合跳过（**#1321**）。改动 `MemoryExtractionScheduler` 时优先跑对应测试文件。
- **Memory Resident Context**（4 条）：由 `indexIncludesGlobalAndCurrentProjectOnly`、`prefetchIsConsumedOnce`、`prefetchNotReadyReturnsNil`、`invalidateRefreshesIndex` 锁定。常驻索引只含全局与会话绑定项目的记忆，不含其它项目；预取结果就绪后只消费一次；未预取或无关查询不产生召回内容；`invalidate` 后索引重建。预取不得阻塞请求，只在就绪时消费（**#1321**）。改动 `MemoryResidentContext` 或 `MemoryTokenMatcher` 时优先跑对应测试文件。
- **Memory Injection Hook**（4 条）：由 `injectsIndexBeforeLastUserMessage`、`consumesPrefetchedRecallOnce`、`respectsTokenBudget`、`appendsWhenNoUserAnchor` 锁定。索引与预取内容插在最新 user 消息之前（稳定历史前缀供供应商前缀缓存命中）；预取召回只注入一次；注入内容总长不超过 `injectedContentTokenBudget * 4` 字符；没有 user 锚点时追加到末尾（**#1321**）。改动 `MemoryLifecycleHooks` 时优先跑对应测试文件。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | 综合 | 存储保存并读取记忆 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `saveAndLoad` |
| 2 | 综合 | 存储更新保留 createdAt | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `saveUpdatesPreservesCreatedAt` |
| 3 | 综合 | 存储列出与删除 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `listAndDelete` |
| 4 | 综合 | SaveMemoryTool 保存并返回成功 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `saveTool` |
| 5 | 综合 | RecallMemoryTool 未找到返回提示 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `recallToolNotFound` |
| 6 | 综合 | 插件注册 4 个记忆工具 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `pluginRegistersTools` |
| 7 | 综合 | 不同 ID 编码后不碰撞：保存、召回、删除互不影响 | 空存储 | 依次保存 `a b`、`a@b`、`a%20b` 后召回/列出/删除 | 三条记录各自独立，删除 `a b` 不影响其余 | P0 | ✅ 已覆盖 | `distinctIDsDoNotCollide` |
| 8 | DeleteMemoryTool | 删除不存在的记忆必须抛出错误而非报成功（**回归 #809**） | 空存储，ID `definitely-missing` 不存在 | 调用 `delete_memory(id, scope=global)` | 抛出 `ToolExecutionError`，不返回成功文案 | P0 | ✅ 已覆盖 | `deletingMissingMemoryThrows` |
| 9 | DeleteMemoryTool | 重复删除同一 ID：首次成功，第二次必须报错（**回归 #809**） | 已保存 ID `once` | 连续两次调用 `delete_memory` | 首次成功且文件被删，第二次抛出 `ToolExecutionError` | P0 | ✅ 已覆盖 | `secondDeleteOfSameIDThrows` |
| 10 | DeleteMemoryTool | 存储层删除不存在的记忆抛出 notFound | 空存储 | 调用 `storage.delete(id: "ghost")` | 抛出 `MemoryError.notFound("ghost")` | P1 | ✅ 已覆盖 | `storageDeleteMissingThrowsNotFound` |
| 11 | ID 穿越防护 | 穿越 id 的文件名编码不得保留真实路径分隔符（**回归 #198**） | — | 调用 `fileName(forID: "../../../outside")` | 结果不含 `/` 与反斜杠，等于 `..%2F..%2F..%2Foutside` | P0 | ✅ 已覆盖 | `fileNameEncodesPathSeparators` |
| 12 | ID 穿越防护 | project 作用域 save 穿越 id 必须落在 Memory 根目录内（**回归 #198**） | 空存储 | save(id 含 `../`, scope=project) | 文件标准化路径仍在根目录内且存在 | P0 | ✅ 已覆盖 | `saveTraversalIDProjectStaysWithinRoot` |
| 13 | ID 穿越防护 | global 作用域 save 穿越 id 必须落在 Memory 根目录内（**回归 #198**） | 空存储 | save(id 含 `../`, scope=global) | 文件标准化路径仍在根目录内且存在 | P0 | ✅ 已覆盖 | `saveTraversalIDGlobalStaysWithinRoot` |
| 14 | ID 穿越防护 | 反斜杠与绝对路径 id 不得逃出 Memory 根目录（**回归 #198**） | 空存储 | save 反斜杠穿越 id 与绝对路径 id `/etc/passwd` | 两者文件均在根目录内，编码不含分隔符 | P0 | ✅ 已覆盖 | `backslashAndAbsoluteIDStayWithinRoot` |
| 15 | ID 穿越防护 | 纯点号 id 不得逃出 Memory 根目录（**回归 #198**） | 空存储 | save(id: "..") 与 save(id: ".") | 两者文件均在根目录内 | P0 | ✅ 已覆盖 | `dotOnlyIDStaysWithinRoot` |
| 16 | ID 穿越防护 | load/delete 穿越 id 仅命中根目录内文件，不触及外部（**回归 #198**） | 已保存穿越 id | load 后 delete 同一 id | 召回内容一致，删除仅移除根目录内文件 | P1 | ✅ 已覆盖 | `loadAndDeleteTraversalIDStayContained` |
| 17 | Project 路径碰撞 | 不同 project 路径编码后不碰撞：保存、召回、删除互不影响（**回归 #197**） | 空存储 | 以 `/tmp/a b` 与 `/tmp/a-b` 各保存 id `architecture` 后召回/列出/删除 | 两条记录目录不同，删除 `/tmp/a b` 不影响 `/tmp/a-b` | P0 | ✅ 已覆盖 | `distinctProjectPathsDoNotCollide` |
| 18 | Project 路径碰撞 | project 路径中的字面量百分号不与编码结果碰撞（**回归 #197**） | 空存储 | 以 `/tmp/a b` 与字面量 `/tmp/a%20b` 各保存 id `architecture` 后召回 | 两条记录目录不同，内容各自独立 | P0 | ✅ 已覆盖 | `projectPathPercentLiteralDoesNotCollide` |
| 19 | Frontmatter 解析 | description 含 --- 时保存读取必须完整还原（**回归 #528**） | 空存储 | save(description: `alpha---beta`, content: `BODY`) 后 load | description 与 content 完整还原，不被截断或混入字段行 | P0 | ✅ 已覆盖 | `descriptionWithDashesRoundTrips` |
| 20 | Frontmatter 解析 | 正文包含整行 --- 时保存读取保持一致 | 空存储 | save(content: `before\n---\nafter`) 后 load | 正文中的整行 --- 不被当作 frontmatter 结束符，内容原样还原 | P1 | ✅ 已覆盖 | `contentWithHorizontalRuleRoundTrips` |
| 21 | Frontmatter 解析 | save_memory→recall_memory 往返不得截断含 --- 的描述（**回归 #528**） | 空存储 | save_memory(description: `alpha---beta`) 后 recall_memory | 输出含完整描述与正文，不泄漏 created/updated 字段行 | P0 | ✅ 已覆盖 | `recallToolRestoresDescriptionWithDashes` |
| 22 | Memory 列表过滤 | 按类型过滤 | 多种类型记忆 | 调用 `MemoryListFilter` 按 type 过滤 | 只返回指定类型 | P1 | ✅ 已覆盖 | `filtersByType` |
| 23 | Memory 列表过滤 | 按查询词匹配名称、描述与 ID | 多条记忆 | 调用 `MemoryListFilter` 传 query | 名称/描述/ID 任一命中即返回 | P1 | ✅ 已覆盖 | `filtersByQueryAcrossFields` |
| 24 | Memory 列表过滤 | 查询词大小写不敏感 | 含大小写差异的记忆 | 调用 `MemoryListFilter` 传不同大小写 query | 命中结果一致 | P1 | ✅ 已覆盖 | `queryIsCaseInsensitive` |
| 25 | Memory 列表过滤 | 类型与查询词同时生效 | 多种类型记忆 | 调用 `MemoryListFilter` 同时传 type 与 query | 两个条件叠加过滤 | P1 | ✅ 已覆盖 | `typeAndQueryCombine` |
| 26 | Memory 列表过滤 | 无过滤条件时返回全部条目 | 多条记忆 | 调用 `MemoryListFilter` 不传过滤 | 返回全部 | P2 | ✅ 已覆盖 | `noFilterReturnsAllItems` |
| 27 | Memory 列表过滤 | 无命中时返回空数组 | 多条记忆 | 调用 `MemoryListFilter` 传不存在的 query | 返回空数组 | P2 | ✅ 已覆盖 | `noMatchReturnsEmpty` |
| 28 | Memory Tools Conversation Scope | save_memory 项目域写入会话项目 A，而非 UI 当前项目 B（**回归 #607**） | UI 当前=B，会话绑定 A | 调用 `executeResult(context:arguments:)` scope=project | 记忆落在 A 域，B 域无该记忆 | P0 | ✅ 已覆盖 | `saveUsesConversationProject` |
| 29 | Memory Tools Conversation Scope | recall_memory 项目域读会话项目 A，而非 UI 当前项目 B（**回归 #607**） | A 域有记忆，UI 当前=B | 调用 `executeResult` scope=project | 读到 A 的记忆；绑定 B 的会话读不到 | P0 | ✅ 已覆盖 | `recallUsesConversationProject` |
| 30 | Memory Tools Conversation Scope | list_memories 项目域只列会话项目 A，不含 UI 当前项目 B（**回归 #607**） | A/B 各有记忆，UI 当前=B | 调用 `executeResult` scope=project | 只列 A 的记忆 | P0 | ✅ 已覆盖 | `listUsesConversationProject` |
| 31 | Memory Tools Conversation Scope | delete_memory 项目域删会话项目 A，UI 当前项目 B 不受影响（**回归 #607**） | A/B 各有同 id 记忆，UI 当前=B | 调用 `executeResult` scope=project | A 域记忆被删，B 域保留 | P0 | ✅ 已覆盖 | `deleteUsesConversationProject` |
| 32 | Memory Tools Conversation Scope | 缺少会话上下文时回退到 UI 当前项目 | UI 当前=B，旧入口无 Context | 调用 `execute(arguments:)` scope=project | 记忆落在当前项目 B 域 | P1 | ✅ 已覆盖 | `fallsBackToCurrentProjectWithoutContext` |
| 33 | RecallMemory 不可读存储 | 存在但 UTF-8 非法的记忆文件：load 必须抛出 storageUnavailable，不得返回 nil（**#788**） | global/demo.md 写入非法 UTF-8 字节 | 调用 `storage.load(id: demo)` | 抛出 `MemoryError.storageUnavailable`，不返回 nil | P0 | ✅ 已覆盖 | `loadThrowsOnInvalidUTF8` |
| 34 | RecallMemory 不可读存储 | recall_memory 对不可读记忆必须报告存储失败，不得误报 not found（**#788**） | global/demo.md 不可读（非法 UTF-8） | 调用 `recall_memory(id=demo, scope=global)` | 抛出 `ToolExecutionError`，文案含 storage unavailable 且不含 not found | P0 | ✅ 已覆盖 | `recallReportsStorageFailureNotNotFound` |
| 35 | RecallMemory 不可读存储 | 文件确实不存在时 load 返回 nil 且 recall 仍报 not found（区分不可读与不存在） | 空存储，ID ghost 不存在 | 调用 `storage.load` 与 `recall_memory` | load 返回 nil；recall 抛出含 not found 的工具错误 | P1 | ✅ 已覆盖 | `absentFileStillReportsNotFound` |
| 36 | RecallMemory 不可读存储 | 存在但无读权限的记忆文件：load 必须抛出 storageUnavailable（**#788**，macOS） | 已保存 perm.md 后 chmod 权限置 0 | 调用 `storage.load(id: perm)` | 抛出 `MemoryError.storageUnavailable`，不返回 nil | P0 | ✅ 已覆盖 | `loadThrowsOnNoReadPermission` |
| 37 | ListMemories 不可枚举目录 | 目录路径被普通文件占位时 list 必须抛出 storageUnavailable，不得返回空（**#529**） | global 目录被普通文件占位 | 调用 `storage.list(scope: global)` | 抛出 `MemoryError.storageUnavailable` | P0 | ✅ 已覆盖 | `listThrowsWhenDirectoryPathIsRegularFile` |
| 38 | ListMemories 不可枚举目录 | list_memories 对不可枚举目录必须抛出存储失败，不得误报暂无记忆（**#529**） | global 目录不可枚举 | 调用 `list_memories(scope=global)` | 抛出 `ToolExecutionError`，文案含 storage unavailable 且不含「暂无」 | P0 | ✅ 已覆盖 | `listToolThrowsWhenDirectoryUnreadable` |
| 39 | ListMemories 不可枚举目录 | 目录成功枚举且为空时仍返回空列表与暂无记忆文案 | 空 global 目录 | 调用 `storage.list` 与 `list_memories` | list 返回空；工具返回「暂无保存的记忆」成功文案 | P1 | ✅ 已覆盖 | `emptyDirectoryStillReportsNoMemories` |
| 40 | ListMemories 不可枚举目录 | 项目目录确实不存在时返回空列表而非抛出 | 不存在的 project 子目录 | 调用 `storage.list(scope: project)` | 返回空列表 | P1 | ✅ 已覆盖 | `missingProjectDirectoryReturnsEmpty` |
| 41 | ListMemories 不可枚举目录 | 目录存在但无读权限时 list 必须抛出 storageUnavailable（**#529**，macOS） | global 目录 chmod 权限置 0 | 调用 `storage.list(scope: global)` | 抛出 `MemoryError.storageUnavailable` | P0 | ✅ 已覆盖 | `listThrowsWhenDirectoryHasNoReadPermission` |
| 42 | 设置页跨项目记忆列表 | 未指定项目时列表必须递归枚举各项目子目录（**#361**） | 两个项目子目录各有一条记忆 | 调用项目域列表（projectPath = nil） | 两条记忆都出现，且路径可还原所属项目 | P0 | ✅ 已覆盖 | `projectScopeNilPathListsAcrossProjectSubdirectories` |
| 43 | 设置页跨项目记忆列表 | 指定项目路径时列表仍只返回该项目子目录的记忆 | 两个项目子目录各有一条记忆 | 调用项目域列表并指定项目路径 | 只返回指定项目的记忆 | P1 | ✅ 已覆盖 | `projectScopeExplicitPathStaysSingleProject` |
| 44 | 设置页跨项目记忆列表 | 按列表返回的精确路径可以删除项目子目录里的记忆（**#361**） | 项目子目录有一条记忆 | 按列表返回的 filePath 删除 | 文件被删除，列表为空 | P1 | ✅ 已覆盖 | `deleteByFilePathRemovesProjectSubdirectoryMemory` |
| 45 | 设置页跨项目记忆列表 | 按路径删除拒绝 Memory 根目录之外的文件 | 根目录外存在普通文件 | 按外部路径调用删除 | 抛出错误，外部文件不受影响 | P0 | ✅ 已覆盖 | `deleteByFilePathRejectsOutsideRoot` |
| 46 | 设置页跨项目记忆列表 | 条目路径能还原所属项目路径，global 条目返回 nil（**#361**） | 项目域与全局各一条记忆 | 从 `filePath` 解析所属项目路径 | project 条目还原原路径，global 条目返回 nil | P1 | ✅ 已覆盖 | `projectPathDerivedFromFilePath` |
| 47 | Memory Extraction Parsing | 裸 JSON 数组正常解析（**#1321**） | 模型返回裸 JSON 数组 | 调用 `MemoryCandidateParser.parse` | 得到全部合法候选 | P0 | ✅ 已覆盖 | `parsesPlainJSONArray` |
| 48 | Memory Extraction Parsing | 带 ```json 围栏与说明文字的输出也能解析（**#1321**） | 输出含围栏与前后说明 | 调用解析 | 仍提取出 JSON 数组内容 | P1 | ✅ 已覆盖 | `parsesFencedJSON` |
| 49 | Memory Extraction Parsing | 包一层 memories 对象也能解析（**#1321**） | 输出为 `{"memories":[...]}` | 调用解析 | 提取出 memories 数组 | P1 | ✅ 已覆盖 | `parsesWrappedMemoriesObject` |
| 50 | Memory Extraction Parsing | 非法类型、空名称与空正文的候选项被丢弃（**#1321**） | 输出混有非法候选 | 调用解析 | 只保留合法候选 | P0 | ✅ 已覆盖 | `dropsInvalidEntries` |
| 51 | Memory Extraction Parsing | 同批内同名候选按大小写/空白归一去重（**#1321**） | 输出含大小写/空白不同的同名候选 | 调用解析 | 只保留第一条 | P0 | ✅ 已覆盖 | `dedupesByNormalizedName` |
| 52 | Memory Extraction Parsing | 单次抽取最多保留 5 条候选（**#1321**） | 输出含 8 条合法候选 | 调用解析 | 结果恰为 5 条 | P1 | ✅ 已覆盖 | `capsAtFiveCandidates` |
| 53 | Memory Extraction Parsing | 路由优先选择 utility 模型（**#1321**） | utility 与主模型都存在 | 调用 `MemoryExtractionRoute.resolve` | 选择 utility 路由 | P0 | ✅ 已覆盖 | `routePrefersUtilityOverMain` |
| 54 | Memory Extraction Parsing | utility 缺失时回退主模型（**#1321**） | 仅主模型存在 | 调用 resolve | 回退主模型路由 | P1 | ✅ 已覆盖 | `routeFallsBackToMain` |
| 55 | Memory Extraction Parsing | 全部路由缺失时返回 nil，不抽取（**#1321**） | 两种路由都缺失 | 调用 resolve | 返回 nil | P1 | ✅ 已覆盖 | `routeNilWhenNeither` |
| 56 | Memory Index Rendering | 空记忆列表不产生索引（**#1321**） | 空列表 | 调用 `MemoryIndexRenderer.render` | 返回 nil | P2 | ✅ 已覆盖 | `returnsNilWhenEmpty` |
| 57 | Memory Index Rendering | 索引总行数不超过 200 行，并提示剩余条数（**#1321**） | 250 条记忆 | 渲染索引 | 总行数 ≤ 200，含「and N more」 | P0 | ✅ 已覆盖 | `capsAt200Lines` |
| 58 | Memory Index Rendering | 提供 token 预算时按字符预算截断（**#1321**） | 50 条长名称记忆，预算 120 token | 渲染索引 | 文本长度 ≤ 480 字符且含截断提示 | P0 | ✅ 已覆盖 | `truncatesToTokenBudget` |
| 59 | Memory Index Rendering | 索引行包含类型、名称与描述（**#1321**） | 一条 feedback 记忆 | 调用 `line(for:)` | 输出 `- [feedback] Name — desc` | P1 | ✅ 已覆盖 | `lineUsesTypeAndDescription` |
| 60 | Memory Index Rendering | 描述为空时索引行只显示名称（**#1321**） | 一条 description 为空的记忆 | 调用 `line(for:)` | 输出 `- [user] Name` | P2 | ✅ 已覆盖 | `skipsDescriptionWhenEmpty` |
| 61 | Memory Extraction Scheduler | completed 回合抽取候选并写入存储（**#1321**） | 回合含实质内容，返回合法 JSON | 触发 `handleTurnFinished` 并等待任务 | 存储中出现抽取的记忆 | P0 | ✅ 已覆盖 | `completedTurnSavesExtractedMemories` |
| 62 | Memory Extraction Scheduler | 快速连续回合合并：进行中只跑一个任务，结束后补跑最新回合（**#1321**） | 首轮抽取被 gate 挂起后第二回合完成 | 连续触发两次并放行 | 第二个回溯返回 nil；共 2 次请求，第二次含最新回合内容 | P0 | ✅ 已覆盖 | `rapidTurnsCoalesce` |
| 63 | Memory Extraction Scheduler | 失败 / 取消 / 挂起回合不抽取（**#1321**） | 回合 endReason 非 completed | 分别触发 finish | 均不发起抽取请求 | P1 | ✅ 已覆盖 | `nonCompletedTurnsDoNotExtract` |
| 64 | Memory Extraction Scheduler | 抽取失败不传播且重试有上限（**#1321**） | LLM 持续失败 | 触发完成回合并等待 | 任务正常结束，请求次数等于最大尝试数 | P0 | ✅ 已覆盖 | `extractionFailureIsBoundedAndSwallowed` |
| 65 | Memory Extraction Scheduler | skip 只跳过下一次完成回合的抽取（**#1321**） | 调用 `skipNextExtraction` 后两回合完成 | 连续触发两次 | 第一次无请求，第二次正常抽取 | P1 | ✅ 已覆盖 | `skipsWhenRequested` |
| 66 | Memory Extraction Scheduler | 与既有同名记忆去重：更新原条目而非新增（**#1321**） | 已存在同名记忆 `keep-me` | 抽取返回同名候选 | 原条目被更新，列表仍为 1 条 | P0 | ✅ 已覆盖 | `deduplicatesAgainstExistingMemories` |
| 67 | Memory Extraction Scheduler | 抽取请求使用解析出的 utility 模型路由（**#1321**） | 路由解析为 provider p / model flash | 触发抽取并检查请求 | `providerID` 与 `modelID` 均为 utility 路由 | P0 | ✅ 已覆盖 | `routesToUtilityModel` |
| 68 | Memory Extraction Scheduler | 无实质内容的回合不抽取（**#1321**） | 回合文本过短 | 触发完成回合并等待 | 不发起抽取请求 | P1 | ✅ 已覆盖 | `nonSubstantiveTurnSkipsExtraction` |
| 69 | Memory Resident Context | 索引包含全局与会话项目的记忆，不含其它项目（**#1321**） | 全局、当前项目、其它项目各有记忆 | 取会话索引文本 | 含全局与当前项目，不含其它项目 | P0 | ✅ 已覆盖 | `indexIncludesGlobalAndCurrentProjectOnly` |
| 70 | Memory Resident Context | 预取结果只在就绪后消费一次（**#1321**） | 存在与查询相关的记忆 | `prefetch` 后消费，再次消费 | 首次返回含记忆内容，第二次为 nil | P1 | ✅ 已覆盖 | `prefetchIsConsumedOnce` |
| 71 | Memory Resident Context | 未预取或无关查询时不产生召回内容（**#1321**） | 无预取 / 查询词与记忆无关 | 调用 consume | 返回 nil | P1 | ✅ 已覆盖 | `prefetchNotReadyReturnsNil` |
| 72 | Memory Resident Context | invalidate 之后索引重建，能看到新写入的记忆（**#1321**） | TTL 很长，缓存已建立 | 写入新记忆后先取索引，再 invalidate 后取索引 | invalidate 前看不到，之后能看到 | P1 | ✅ 已覆盖 | `invalidateRefreshesIndex` |
| 73 | Memory Injection Hook | 索引注入在最新 user 消息之前（**#1321**） | 3 条消息，末条为 user | 调用 `willSendToLLM` | system 消息插在末条 user 之前，内容含 Memory Index | P0 | ✅ 已覆盖 | `injectsIndexBeforeLastUserMessage` |
| 74 | Memory Injection Hook | 预取召回只注入一次（**#1321**） | 回合开始预取完成 | 连续调用两次 `willSendToLLM` | 第一次含 Relevant Memories，第二次不含 | P1 | ✅ 已覆盖 | `consumesPrefetchedRecallOnce` |
| 75 | Memory Injection Hook | 注入内容遵守 token 预算（**#1321**） | 30 条记忆，预算 100 token | 调用 `willSendToLLM` | 注入 1 条 system 消息，长度 ≤ 400 字符 | P0 | ✅ 已覆盖 | `respectsTokenBudget` |
| 76 | Memory Injection Hook | 没有 user 锚点时注入追加到末尾（**#1321**） | 仅 1 条 assistant 消息 | 调用 `willSendToLLM` | 消息数 +1，末条含 Memory Index | P2 | ✅ 已覆盖 | `appendsWhenNoUserAnchor` |

> 说明：全部 **76 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。

> 变异验证（#788）：把 `MemoryFileStorage.load` 改回 `guard fileExists, let raw = try? String(contentsOf:encoding:.utf8) else { return nil }`（吞掉读取错误），
> `loadThrowsOnInvalidUTF8`、`recallReportsStorageFailureNotNotFound`、`loadThrowsOnNoReadPermission` 立即变红
> （不可读文件被当作不存在，recall 误报 not found），`absentFileStillReportsNotFound` 仍绿；
> 恢复 do/catch 抛出 `storageUnavailable` 后全绿。

> 变异验证（#529）：把 `MemoryFileStorage.list` 改回 `guard let contents = try? contentsOfDirectory(...) else { return [] }`（吞掉枚举失败），
> `listThrowsWhenDirectoryPathIsRegularFile`、`listToolThrowsWhenDirectoryUnreadable`、`listThrowsWhenDirectoryHasNoReadPermission` 立即变红
> （不可枚举目录被当作空列表，工具误报暂无记忆），`emptyDirectoryStillReportsNoMemories` 与 `missingProjectDirectoryReturnsEmpty` 仍绿；
> 恢复 do/catch 抛出 `storageUnavailable` 后 41 条全绿。

> 变异验证（#1321）：把 `MemoryIndexRenderer` 的条目上限改回 `maximumLines - 3`（漏算标题内部的换行），
> `capsAt200Lines` 立即变红（总行数 201）；去掉 token 预算预留的尾注/截断行字符，`truncatesToTokenBudget` 变红；
> 把 `MemoryExtractionScheduler` 的 `rerunPending` 合并逻辑删除，`rapidTurnsCoalesce` 变红；
> 关闭完成后对 `resident.invalidate()` 的调用，`invalidateRefreshesIndex` 变红。恢复后全绿。

## 覆盖率统计

- P0: 已覆盖 38 / 38
- P1: 已覆盖 33 / 33
- P2: 已覆盖 5 / 5
- **合计: 76 / 76**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（38 条）
- **P1**: 其余功能性用例（33 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（5 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 76 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginMemory
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」

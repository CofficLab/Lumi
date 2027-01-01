import ProviderEditor
import Foundation
import KitKeychain
import LumiLoggingKit
import Combine

@MainActor
public class DatabaseViewModel: ObservableObject, SuperLog {
    public nonisolated static let emoji = "🗄️"
    public nonisolated static let verbose: Bool = false
    @Published var configs: [DatabaseConfig] = []
    @Published var selectedConfig: DatabaseConfig?
    @Published var queryText: String = "SELECT * FROM sqlite_master;" {
        didSet { refreshStatementCount() }
    }
    /// 工具栏「Run All (N)」的语句条数，仅在 `queryText` 变化时经 memo 缓存重算（#1254）。
    /// 视图读取这个存储值（O(1)），不再在每次 body 求值时重新 split 整段脚本。
    @Published public private(set) var statementCount: Int = 0
    private var statementCountCache = StatementCountCache()
    @Published var queryResult: QueryResult?
    @Published var errorMessage: String?
    @Published var isConnected: Bool = false
    @Published var isLoading: Bool = false
    @Published var redisKeys: [String] = []
    @Published var sqliteTables: [String] = []
    @Published var selectedSQLiteTable: String?
    /// 侧边栏当前展示的内容：数据浏览（Tables/Keys）或连接列表。
    @Published public var sidebarMode: DatabaseSidebarMode = .browser

    /// 结构元数据缓存（表/列/索引等），侧边栏对象树与结构 Tab 共用。
    public let schemaCache = SchemaCacheService()

    /// 右侧 Inspector 是否可见（结构详情 / ER 图 / EXPLAIN 等将放在这里）。
    @Published public var inspectorVisible: Bool = false

    // MARK: - 表浏览状态（统一分页）

    /// 当前在主区打开的表/视图对象；nil 表示未打开（显示 SQL 编辑器）。
    @Published public var openTableObject: DatabaseObject?
    /// 当前打开对象的完整结构，供 Inspector 与数据编辑共用。
    @Published public private(set) var selectedTableSchema: TableSchema?
    /// 表结构是否正在加载。
    @Published public private(set) var isLoadingTableSchema: Bool = false
    /// 表结构加载失败信息；不覆盖查询区的通用错误。
    @Published public private(set) var tableSchemaError: String?
    /// 当前表结构的暂存变更；必须经预览确认后才会执行。
    @Published public private(set) var schemaChangeManager: SchemaChangeManager?
    @Published public var showSchemaChangePreview: Bool = false
    /// 当前页码（从 0 起）。
    @Published public var tablePage: Int = 0
    /// 每页行数。
    @Published public var tablePageSize: Int = 100
    /// 表的总行数（精确 COUNT，后台异步填充；nil 表示未知）。
    @Published public var tableRowCount: Int?
    /// 服务端排序（列名 + 方向）；nil 表示不排序。
    @Published public var tableOrderBy: (column: String, ascending: Bool)?

    /// 当前打开表的变更跟踪队列；无主键或未打开表时为 nil（不可编辑）。
    @Published public var changeManager: TableChangeManager?
    /// 是否正在展示「Preview SQL」面板。
    @Published public var showChangePreview: Bool = false

    /// 多语句执行的结果（每语句一条）；为空时表示当前是单语句模式。
    @Published public var multiExecutions: [StatementExecution] = []
    /// 多结果当前选中的 tab 索引。
    @Published public var selectedExecutionIndex: Int = 0

    /// 查询历史（UI 通过此状态渲染）。
    @Published public var history: [QueryHistoryEntry] = []
    /// 是否显示历史面板。
    @Published public var showHistory: Bool = false
    /// 历史搜索关键字。
    @Published public var historySearchText: String = ""

    private let historyStore = QueryHistoryStore.shared

    public func toggleInspector() {
        inspectorVisible.toggle()
    }

    /// 重算语句条数；文本未变时缓存直接返回，不触发解析（#1254）。
    /// 只有计数真正变化才发布，避免无关刷新引起多余的 objectWillChange。
    private func refreshStatementCount() {
        let newCount = statementCountCache.count(for: queryText)
        if newCount != statementCount {
            statementCount = newCount
        }
    }

    private let manager: DatabaseManagerCore
    /// 连接凭据的 Keychain 存储；可注入以便测试模拟写入失败。
    private let keychain: KeychainStore

    /// 宿主注入的嵌入式编辑器能力（语法高亮）；nil 时 View 退回 TextEditor。
    @Published public var embeddedEditorProvider: (any EditorEmbeddedEditorProviding)?
    nonisolated(unsafe) private var connectedConfigId: UUID?
    /// 连接代际：每次连接/断开都自增。
    ///
    /// 查询、加载键列表等异步操作返回时必须校验代际，避免旧连接（或慢查询）
    /// 的结果覆盖掉新连接已经写入的状态。
    private var connectionGeneration: Int = 0
    /// 是否已尝试过自动重连（每次启动只自动连一次）。
    private var didAutoConnect = false
    private let defaults: UserDefaults
    private var initialLoadTask: Task<Void, Never>?
    private var initialLoadGeneration: Int = 0

    public convenience init() {
        self.init(loadSavedConfigs: true)
    }

    /// 初始化：`loadSavedConfigs == true` 时先立即给出内存 demo 连接，再在后台线程
    /// 以免弹窗方式读取 UserDefaults 与 Keychain 已存配置（避免启动/打开面板卡在主线程）。
    /// `loadSavedConfigs == false` 保持同步 demo 初始化，供测试隔离使用。
    /// `manager` 可注入，用于构造可控延迟的驱动复现连接竞态。
    public init(
        loadSavedConfigs: Bool,
        manager: DatabaseManagerCore = .shared,
        keychain: KeychainStore? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.manager = manager
        self.keychain = keychain ?? DatabaseConnectionStore.keychain
        self.defaults = defaults
        Task {
            await DatabaseDriverBootstrap.registerBuiltinsIfNeeded(on: manager)
        }
        if Self.verbose {
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.info("\(Self.t)初始化数据库视图模型")
            }
        }
        let demoConfig = DatabaseConfig(name: "Demo SQLite", type: .sqlite, database: ":memory:")
        configs = [demoConfig]
        if loadSavedConfigs {
            startInitialConfigLoad(fallbackDemo: demoConfig)
        } else {
            for config in configs {
                Task {
                    await DatabaseAgentConnectionRegistry.shared.upsert(config)
                }
            }
        }
        // didSet 不会在默认值初始化时触发，这里手动 seeding 一次（#1254）。
        refreshStatementCount()
    }

    private func startInitialConfigLoad(fallbackDemo: DatabaseConfig) {
        let generation = initialLoadGeneration
        let keychainStore = keychain
        let configsData = self.defaults.data(forKey: DatabaseConnectionStore.configsStorageKey)
        initialLoadTask = Task { @MainActor [weak self] in
            let saved = await Task.detached(priority: .userInitiated) {
                DatabaseConnectionStore.loadConfigs(
                    data: configsData,
                    keychain: keychainStore,
                    allowInteraction: false
                )
            }.value
            self?.applyInitialLoadedConfigs(
                saved,
                generation: generation,
                fallbackDemo: fallbackDemo
            )
        }
    }

    private func applyInitialLoadedConfigs(
        _ saved: [DatabaseConfig],
        generation: Int,
        fallbackDemo: DatabaseConfig
    ) {
        guard initialLoadGeneration == generation else { return }
        let resolved = saved.isEmpty ? [fallbackDemo] : saved
        configs = resolved
        for config in resolved {
            Task {
                await DatabaseAgentConnectionRegistry.shared.upsert(config)
            }
        }
    }

    /// 等待后台初始配置加载结束（已完成时立即返回），供测试与自动连接前对齐。
    public func waitForInitialConfigLoad() async {
        if let initialLoadTask {
            await initialLoadTask.value
        }
    }

    /// 先等已存配置后台恢复完成，再按「上次连接」记录尝试自动重连。
    public func autoConnectAfterInitialLoadIfNeeded() async {
        await waitForInitialConfigLoad()
        autoConnectIfNeeded()
    }

    deinit {
        let configId = connectedConfigId
        Task { [manager, configId] in
            guard let configId else { return }
            await manager.disconnect(configId: configId)
        }
    }

    public func addConfig(_ config: DatabaseConfig) throws {
        var updated = configs
        updated.append(config)
        // 先持久化成功再更新内存列表：Keychain 写入失败时抛出，
        // 配置不会出现在列表里，表单据此保留用户输入并报错（#569）。
        try DatabaseConnectionStore.saveConfigs(updated, keychain: keychain, defaults: defaults)
        initialLoadGeneration += 1
        configs = updated
        Task {
            await DatabaseAgentConnectionRegistry.shared.upsert(config)
        }
    }

    /// 编辑已存在的连接配置（保留 id）。若表单里密码留空，沿用已存密码，避免误清空。
    /// 若当前正连着该连接，则用新配置断开重连。
    public func updateConfig(_ config: DatabaseConfig) throws {
        guard let index = configs.firstIndex(where: { $0.id == config.id }) else { return }
        var updated = config
        if (updated.password?.isEmpty ?? true) {
            updated.password = configs[index].password
        }
        let wasConnected = (selectedConfig?.id == config.id && isConnected)
        var newConfigs = configs
        newConfigs[index] = updated
        // 持久化成功才提交内存改动，失败时抛出并保留原配置（#569）。
        try DatabaseConnectionStore.saveConfigs(newConfigs, keychain: keychain, defaults: defaults)
        initialLoadGeneration += 1
        configs = newConfigs
        Task { await DatabaseAgentConnectionRegistry.shared.upsert(updated) }

        if wasConnected {
            Task {
                await disconnect()
                await connect(config: updated)
            }
        } else if selectedConfig?.id == config.id {
            // 未连接但已选中：同步选中引用，让侧边栏/UI 立即反映新名称等
            selectedConfig = updated
        }
    }

    /// 移除一个已保存的连接。如果删除的是当前连接，先断开再删除。
    public func removeConfig(_ config: DatabaseConfig) throws {
        if selectedConfig?.id == config.id {
            Task { await disconnect() }
        }
        var newConfigs = configs
        newConfigs.removeAll { $0.id == config.id }
        DatabaseConnectionStore.deletePassword(for: config.id, keychain: keychain)
        try DatabaseConnectionStore.saveConfigs(newConfigs, keychain: keychain, defaults: defaults)
        initialLoadGeneration += 1
        configs = newConfigs
        Task {
            await DatabaseAgentConnectionRegistry.shared.remove(id: config.id)
        }
    }

    /// 仅在首次进入数据库 UI 时尝试一次自动重连上次使用的连接。
    /// 显式断开后 `lastSelectedConfigID` 会被清空，因此断开过的连接不会自动连回来。
    public func autoConnectIfNeeded() {
        guard !didAutoConnect, !isConnected else { return }
        didAutoConnect = true
        guard let lastID = DatabaseConnectionStore.lastSelectedConfigID(in: defaults),
              let config = configs.first(where: { $0.id == lastID }) else { return }
        Task { await connect(config: config) }
    }
    
    /// 测试连接（供连接表单使用），复用内置驱动注册逻辑。
    public func testConnection(config: DatabaseConfig) async throws {
        await DatabaseDriverBootstrap.registerBuiltinsIfNeeded(on: manager)
        try await manager.probe(config: config)
    }

    public func connect(config: DatabaseConfig) async {
        let generation = beginConnectionGeneration()
        await DatabaseDriverBootstrap.registerBuiltinsIfNeeded(on: manager)
        guard connectionGeneration == generation else { return }
        await DatabaseAgentConnectionRegistry.shared.upsert(config)
        guard connectionGeneration == generation else { return }
        if Self.verbose {
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.info("\(self.t)连接数据库: \(config.name)")
            }
        }
        isLoading = true
        errorMessage = nil
        do {
            _ = try await manager.connect(config: config)
            // 连接期间用户已切换/断开：回收刚建立的连接，不再写任何状态。
            guard connectionGeneration == generation else {
                await manager.disconnect(configId: config.id)
                return
            }
            let previousConfigId = selectedConfig?.id
            selectedConfig = config
            connectedConfigId = config.id
            isConnected = true
            queryResult = nil
            redisKeys = []
            sqliteTables = []
            selectedSQLiteTable = nil
            openTableObject = nil
            selectedTableSchema = nil
            tableSchemaError = nil
            tableRowCount = nil
            changeManager = nil
            schemaChangeManager = nil
            // 切换连接时清掉旧连接的结构缓存；新连接的缓存随后由 refreshSidebarObjects 重建。
            if let previousConfigId {
                schemaCache.invalidate(configId: previousConfigId)
            }
            // 记住这次连接，下次自动重连
            DatabaseConnectionStore.setLastSelectedConfigID(config.id, in: defaults)
            
            // 根据类型设置默认查询/命令
            switch config.type {
            case .postgresql:
                queryText = "SELECT table_name FROM information_schema.tables WHERE table_schema='public';"
            case .mysql:
                queryText = "SHOW TABLES;"
            case .redis:
                queryText = "SCAN 0 MATCH * COUNT 50"
                await loadRedisKeys()
            case .sqlite:
                if config.database == ":memory:" {
                    try await initDemoData(configId: config.id)
                }
                await loadSQLiteTables()
            }

            // 为侧边栏对象树预加载可见分类（表/视图/例程），MySQL/PG 由此不再空白。
            await refreshSidebarObjects()

            guard connectionGeneration == generation else { return }

            if let previousConfigId, previousConfigId != config.id {
                await manager.disconnect(configId: previousConfigId)
            }

            if Self.verbose {
                if DatabaseManagerPluginSupport.verbose {
                                    DatabaseManagerPluginSupport.logger.info("\(self.t)数据库连接成功: \(config.name)")
                }
            }
        } catch {
            guard connectionGeneration == generation else { return }
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.error("\(self.t)数据库连接失败: \(error.localizedDescription)")
            }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    public func disconnect() async {
        guard let config = selectedConfig else { return }
        let generation = beginConnectionGeneration()
        if Self.verbose {
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.info("\(self.t)断开数据库连接: \(config.name)")
            }
        }
        await manager.disconnect(configId: config.id)
        // 断开等待期间又建立了新连接：不要清掉新连接的状态。
        guard connectionGeneration == generation else { return }
        isConnected = false
        isLoading = false
        selectedConfig = nil
        connectedConfigId = nil
        queryResult = nil
        redisKeys = []
        sqliteTables = []
        selectedSQLiteTable = nil
        openTableObject = nil
        selectedTableSchema = nil
        tableSchemaError = nil
        tableRowCount = nil
        changeManager = nil
        schemaChangeManager = nil
        schemaCache.invalidate(configId: config.id)
        // 显式断开后，下次不再自动重连这个连接
        DatabaseConnectionStore.setLastSelectedConfigID(nil, in: defaults)
    }

    /// 开始一次新的连接代际，使此前所有在途异步操作失效。
    private func beginConnectionGeneration() -> Int {
        connectionGeneration += 1
        return connectionGeneration
    }

    /// 异步操作返回后校验：仍是同一代、同一条连接时才允许写回状态。
    private func isCurrentConnection(_ generation: Int, configId: UUID) -> Bool {
        connectionGeneration == generation && connectedConfigId == configId
    }

    public func executeQuery() async {
        let generation = connectionGeneration
        let sql = queryText
        guard let config = selectedConfig else {
            errorMessage = "未连接到数据库"
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.error("\(self.t)执行查询失败: 未连接到数据库")
            }
            return
        }
        guard let connection = await manager.getConnection(for: config.id) else {
            guard isCurrentConnection(generation, configId: config.id) else { return }
            errorMessage = "未连接到数据库"
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.error("\(self.t)执行查询失败: 未连接到数据库")
            }
            return
        }
        // 取连接期间用户可能已经切走：旧连接的结果不允许再落到界面上。
        guard isCurrentConnection(generation, configId: config.id) else { return }

        if Self.verbose {
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.info("\(self.t)执行查询: \(sql.prefix(50))...")
            }
        }

        isLoading = true
        errorMessage = nil
        // 单语句模式：清掉多结果 tab 栏。
        multiExecutions = []

        do {
            // Redis 读命令与 SQL 读语句共用同一判定，避免两处前缀列表漂移。
            if Self.isReadStatement(sql, type: config.type) {
                let result = try await connection.query(sql, params: nil)
                guard isCurrentConnection(generation, configId: config.id) else { return }
                queryResult = result
                if Self.verbose {
                    if DatabaseManagerPluginSupport.verbose {
                                                DatabaseManagerPluginSupport.logger.info("\(self.t)查询成功，返回 \(result.rows.count) 行")
                    }
                }
            } else {
                let affected = try await connection.execute(sql, params: nil)
                guard isCurrentConnection(generation, configId: config.id) else { return }
                queryResult = QueryResult(columns: ["Result"], rows: [[.string("Success. Rows affected: \(affected)")]], rowsAffected: affected)
                if Self.verbose {
                    if DatabaseManagerPluginSupport.verbose {
                                                DatabaseManagerPluginSupport.logger.info("\(self.t)执行成功，影响 \(affected) 行")
                    }
                }
            }
        } catch {
            guard isCurrentConnection(generation, configId: config.id) else { return }
            if DatabaseManagerPluginSupport.verbose {
                            DatabaseManagerPluginSupport.logger.error("\(self.t)查询执行失败: \(error.localizedDescription)")
            }
            errorMessage = error.localizedDescription
        }
        guard isCurrentConnection(generation, configId: config.id) else { return }
        isLoading = false
        // 成功或失败都记历史（失败时用户可能想重试/修改）。
        await recordExecutedSQLs([sql], config: config)
    }

    /// 把 `queryText` 按 `;` 拆成多条语句依次执行（事务不包裹：跨引擎语义不一致）。
    ///
    /// - 每条语句独立计时、独立捕获结果/错误；
    /// - 任一语句失败仍继续执行后续语句（与 TablePro 默认行为一致）；
    /// - 结果填入 ``multiExecutions``，同时 ``queryResult`` 指向最后一条成功语句的结果，
    ///   保持单结果视图的向后兼容。
    public func executeAllStatements() async {
        let statements = SQLStatementParser.split(queryText)
        guard !statements.isEmpty else { return }
        // 单条语句走既有路径（保持行为一致，也避免多结果 UI 在单语句时显得啰嗦）。
        if statements.count == 1 {
            await executeQuery()
            return
        }

        let generation = connectionGeneration
        guard let config = selectedConfig,
              let connection = await manager.getConnection(for: config.id) else {
            errorMessage = "未连接到数据库"
            return
        }
        guard isCurrentConnection(generation, configId: config.id) else { return }

        isLoading = true
        errorMessage = nil
        multiExecutions = []
        queryResult = nil
        var executions: [StatementExecution] = []
        var lastSuccess: QueryResult?

        for stmt in statements {
            let start = Date()
            var exec = StatementExecution(sql: stmt)
            do {
                if Self.isReadStatement(stmt, type: config.type) {
                    let result = try await connection.query(stmt, params: nil)
                    guard isCurrentConnection(generation, configId: config.id) else { return }
                    exec.result = result
                    lastSuccess = result
                } else {
                    let affected = try await connection.execute(stmt, params: nil)
                    guard isCurrentConnection(generation, configId: config.id) else { return }
                    let result = QueryResult(
                        columns: ["Result"],
                        rows: [[.string("OK. Rows affected: \(affected)")]],
                        rowsAffected: affected
                    )
                    exec.result = result
                    lastSuccess = result
                }
            } catch {
                guard isCurrentConnection(generation, configId: config.id) else { return }
                exec.errorMessage = error.localizedDescription
            }
            exec.durationMs = Date().timeIntervalSince(start) * 1000
            executions.append(exec)
        }

        multiExecutions = executions
        queryResult = lastSuccess
        selectedExecutionIndex = 0
        isLoading = false
        await recordExecutedSQLs(statements, config: config)
    }

    /// Redis 只读命令集合（按首个命令词精确匹配）。
    /// 不含 CONFIG/CLIENT/COMMAND/MEMORY 等多词命令：其子命令有读有写，
    /// 仅凭首词无法区分，统一交给 execute，避免把写子命令误判为读。
    private static let redisReadCommands: Set<String> = [
        // string / bit
        "GET", "MGET", "GETRANGE", "SUBSTR", "STRLEN", "GETBIT", "BITCOUNT", "BITPOS",
        // keys
        "KEYS", "SCAN", "TYPE", "EXISTS", "TTL", "PTTL", "EXPIRETIME", "PEXPIRETIME",
        "RANDOMKEY", "DUMP", "DBSIZE",
        // hash
        "HGET", "HGETALL", "HMGET", "HKEYS", "HVALS", "HLEN", "HEXISTS", "HSTRLEN", "HRANDFIELD",
        // list
        "LRANGE", "LLEN", "LINDEX", "LPOS",
        // set
        "SMEMBERS", "SCARD", "SISMEMBER", "SMISMEMBER", "SRANDMEMBER",
        "SUNION", "SINTER", "SDIFF", "SINTERCARD",
        // sorted set
        "ZRANGE", "ZRANGEBYSCORE", "ZRANGEBYLEX", "ZREVRANGE", "ZREVRANGEBYSCORE", "ZREVRANGEBYLEX",
        "ZCARD", "ZSCORE", "ZMSCORE", "ZCOUNT", "ZLEXCOUNT", "ZRANK", "ZREVRANK", "ZRANDMEMBER",
        "ZUNION", "ZINTER", "ZDIFF", "ZINTERCARD",
        // hyperloglog / geo
        "PFCOUNT", "GEOPOS", "GEODIST", "GEOHASH", "GEOSEARCH",
        // server info（只读）
        "INFO", "PING", "ECHO", "TIME", "LASTSAVE", "LOLWUT",
    ]

    /// 判断一条 SQL 是否为"读"语句（走 query 路径）而非"写"（走 execute 路径）。
    public static func isReadStatement(_ sql: String, type: DatabaseType) -> Bool {
        if type == .redis {
            // 按首个命令词精确匹配：hasPrefix 会把 GETSET/GETDEL/ZRANGESTORE 等写入
            // 误判为读。KEYS/TYPE 等只读命令必须走 query 才能展示真实 RESP 值，
            // 否则被送进 execute，数组/简单字符串被统一折算成 1/0 而丢掉内容（#277）。
            let command = sql.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: { $0.isWhitespace })
                .first.map { $0.uppercased() } ?? ""
            return Self.redisReadCommands.contains(command)
        }
        let upper = SQLStatementParser.stripLiteralsAndComments(sql)
            .uppercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return upper.hasPrefix("SELECT") || upper.hasPrefix("PRAGMA")
            || upper.hasPrefix("SHOW") || upper.hasPrefix("DESCRIBE")
            // WITH ... SELECT（CTE）同样产生结果行，必须走 query 才能把行展示出来；
            // 否则被当成写入送进 execute，只回一个影响行数而丢掉结果集（#276）。
            || upper.hasPrefix("WITH")
            // DML ... RETURNING 也产生结果行，必须走 query 才能把返回行展示出来。
            || upper.contains("RETURNING")
    }

    // MARK: - 查询历史

    /// 加载最近 N 条历史到 ``history``。
    public func loadRecentHistory(limit: Int = 100) async {
        history = await historyStore.recent(limit: limit)
    }

    /// 按关键字搜索历史。
    public func searchHistory(_ query: String) async {
        historySearchText = query
        history = await historyStore.search(query)
    }

    /// 把一条历史条目载入编辑器（替换 queryText）。
    public func loadHistoryEntry(_ entry: QueryHistoryEntry) {
        queryText = entry.sql
        showHistory = false
    }

    /// 删除某条历史。
    public func deleteHistoryEntry(_ entry: QueryHistoryEntry) async {
        await historyStore.delete(id: entry.id)
        await loadRecentHistory()
    }

    /// 清空全部历史。
    public func clearHistory() async {
        await historyStore.clear()
        history.removeAll()
    }

    /// 记录已执行的 SQL（多语句时按语句逐条记）。
    ///
    /// `config` 由调用方在执行前快照传入：查询返回时连接可能已经切换，
    /// 历史必须归属真正执行它的连接。
    private func recordExecutedSQLs(_ statements: [String], config: DatabaseConfig) async {
        for sql in statements {
            await historyStore.record(sql: sql, configName: config.name, database: config.database)
        }
        await loadRecentHistory()
    }

    /// 加载 Redis 键列表（循环 SCAN 直到游标归零，带安全上限避免巨型键空间卡死）。
    public func loadRedisKeys() async {
        let generation = connectionGeneration
        guard let config = selectedConfig, config.type == .redis else { return }
        guard let connection = await manager.getConnection(for: config.id) else { return }
        guard isCurrentConnection(generation, configId: config.id) else { return }
        guard let redis = connection as? RedisConnection else {
            errorMessage = "Redis 连接类型异常"
            return
        }
        do {
            var cursor = "0"
            var keys: [String] = []
            /// 单次加载的安全上限，避免在生产键空间（数百万键）里无止境扫描。
            let safetyCap = 10_000
            repeat {
                let step = try await redis.scanKeys(cursor: cursor, match: "*", count: 200)
                guard isCurrentConnection(generation, configId: config.id) else { return }
                keys.append(contentsOf: step.keys)
                cursor = step.nextCursor
            } while cursor != "0" && keys.count < safetyCap
            guard isCurrentConnection(generation, configId: config.id) else { return }
            redisKeys = keys
        } catch {
            guard isCurrentConnection(generation, configId: config.id) else { return }
            errorMessage = error.localizedDescription
        }
    }
    
    /// 打开指定 Redis 键（设置查询并执行 GET）
    public func openRedisKey(_ key: String) async {
        // 键可能含空格/引号/反斜杠，必须引用后再拼进命令，
        // 否则 tokenize 会把它拆成多个参数，GET 报参数个数错误（#282）。
        queryText = "GET \(RedisCommandParser.quote(key))"
        await executeQuery()
    }

    /// 加载当前连接在侧边栏可见的对象分类（表/视图/例程…），结果写入 ``schemaCache``。
    /// MySQL/PG 首次连接后侧边栏不再为空，全靠这里填充。
    public func refreshSidebarObjects() async {
        let generation = connectionGeneration
        guard let config = selectedConfig, config.type != .redis else { return }
        guard let connection = await manager.getConnection(for: config.id) else { return }
        guard isCurrentConnection(generation, configId: config.id) else { return }
        let database: String? = config.type == .sqlite ? nil : config.database
        for kind in config.type.sidebarObjectKinds {
            guard isCurrentConnection(generation, configId: config.id) else { return }
            // 这是用户可见的 Reload：必须绕过缓存重新读库，
            // 否则新建/删除表后对象树仍显示旧结构。
            _ = try? await schemaCache.objects(
                for: config,
                kind: kind,
                database: database,
                schema: nil,
                connection: connection,
                refresh: true
            )
        }
    }

    /// 统一打开一个数据库对象。表/视图进入分页浏览主区；其它对象暂不处理。
    public func openObject(_ object: DatabaseObject) async {
        guard let config = selectedConfig else { return }
        switch object.kind {
        case .table, .view, .materializedView:
            openTableObject = object
            selectedTableSchema = nil
            tableSchemaError = nil
            tablePage = 0
            tableRowCount = nil
            tableOrderBy = nil
            changeManager = nil
            schemaChangeManager = nil
            // 兼容旧 UI（空状态判断等）
            if config.type == .sqlite { selectedSQLiteTable = object.name }
            await loadSelectedTableSchema()
            await loadTablePage()
        case .procedure, .function, .index, .trigger:
            // 例程/索引/触发器暂不在主区打开（留给后续结构 Tab）
            break
        }
    }

    /// 关闭表浏览，回到 SQL 编辑器。
    public func closeTableBrowser() {
        openTableObject = nil
        selectedTableSchema = nil
        tableSchemaError = nil
        schemaChangeManager = nil
        tableRowCount = nil
        queryResult = nil
    }

    /// 从表浏览切到 SQL 编辑器，但保留当前 queryText/queryResult（让用户可基于浏览语句继续编辑）。
    public func switchToQueryEditor() {
        openTableObject = nil
        selectedTableSchema = nil
        tableSchemaError = nil
        schemaChangeManager = nil
    }

    /// 加载当前对象结构；刷新时绕过缓存重新读取数据库 catalog。
    public func loadSelectedTableSchema(refresh: Bool = false) async {
        let generation = connectionGeneration
        guard let config = selectedConfig, let object = openTableObject else { return }
        guard let connection = await manager.getConnection(for: config.id) else {
            tableSchemaError = "Not connected to database"
            return
        }
        guard isCurrentConnection(generation, configId: config.id) else { return }

        isLoadingTableSchema = true
        tableSchemaError = nil
        defer {
            // 连接已切换时由更新的加载负责收尾，旧任务不要提前关掉进度。
            if generation == connectionGeneration {
                isLoadingTableSchema = false
            }
        }

        do {
            let schema = try await schemaCache.tableSchema(
                for: object,
                config: config,
                connection: connection,
                refresh: refresh
            )
            guard isCurrentConnection(generation, configId: config.id),
                  openTableObject?.id == object.id else { return }
            selectedTableSchema = schema
            if schemaChangeManager?.hasChanges != true {
                schemaChangeManager = SchemaChangeManager(table: object, columns: schema.columns, indexes: schema.indexes)
            }
            if changeManager?.hasChanges != true {
                changeManager = TableChangeManager(table: object, schema: schema)
            }
        } catch {
            guard isCurrentConnection(generation, configId: config.id),
                  openTableObject?.id == object.id else { return }
            selectedTableSchema = nil
            changeManager = nil
            schemaChangeManager = nil
            tableSchemaError = error.localizedDescription
        }
    }

    public var pendingSchemaChangeSQL: [String] {
        guard let config = selectedConfig else { return [] }
        return schemaChangeManager?.statements(for: config.type) ?? []
    }

    public func stageAddColumn(_ draft: NewTableColumnDraft) throws {
        try schemaChangeManager?.stageAdd(draft)
        objectWillChange.send()
    }

    public func stageRenameColumn(_ column: TableColumn, to name: String) throws {
        try schemaChangeManager?.stageRename(column, to: name)
        objectWillChange.send()
    }

    public func stageDropColumn(_ column: TableColumn) throws {
        try schemaChangeManager?.stageDrop(column)
        objectWillChange.send()
    }

    public func stageAddIndex(_ draft: NewTableIndexDraft) throws {
        try schemaChangeManager?.stageAddIndex(draft)
        objectWillChange.send()
    }

    public func stageDropIndex(_ index: TableIndex) throws {
        try schemaChangeManager?.stageDropIndex(index)
        objectWillChange.send()
    }

    public func removeSchemaChange(id: UUID) {
        schemaChangeManager?.remove(id: id)
        objectWillChange.send()
    }

    public func discardSchemaChanges() {
        schemaChangeManager?.discardAll()
        objectWillChange.send()
    }

    public func saveSchemaChanges() async {
        guard let config = selectedConfig,
              let manager = schemaChangeManager,
              manager.hasChanges else { return }
        // 结构变更若重命名/删除了仍有未保存数据编辑的列，数据变更管理器持有的旧 schema
        // 快照会生成引用已不存在列名的 SQL（如 UPDATE ... SET "name"），保存必然失败。
        // 明确阻止并要求用户先保存/放弃数据编辑，绝不静默用旧 schema 生成必失败的 SQL（#583）。
        if let dataChanges = changeManager, dataChanges.hasChanges {
            let invalidatedColumns = Set(manager.changes.flatMap { change -> [String] in
                switch change {
                case .renameColumn(_, let oldName, _): return [oldName]
                case .dropColumn(_, let column): return [column.name]
                case .addColumn, .addIndex, .dropIndex: return []
                }
            })
            let conflict = invalidatedColumns.intersection(dataChanges.referencedColumnNames)
            if !conflict.isEmpty {
                tableSchemaError = "结构变更会改动仍有未保存数据编辑的列（\(conflict.sorted().joined(separator: ", "))）。请先保存或放弃这些数据编辑，再应用结构变更。"
                return
            }
        }
        guard let connection = await self.manager.getConnection(for: config.id) else {
            tableSchemaError = "Not connected to database"
            return
        }

        let statements = manager.statements(for: config.type)
        isLoadingTableSchema = true
        tableSchemaError = nil
        do {
            let transaction = try await connection.beginTransaction()
            do {
                for statement in statements {
                    _ = try await transaction.execute(statement, params: nil)
                }
                try await transaction.commit()
            } catch {
                try? await transaction.rollback()
                throw error
            }
            manager.discardAll()
            await loadSelectedTableSchema(refresh: true)
            await loadTablePage()
        } catch {
            tableSchemaError = error.localizedDescription
        }
        isLoadingTableSchema = false
    }

    /// 加载当前页数据（`SELECT * FROM ... [ORDER BY ...] LIMIT pageSize OFFSET page*pageSize`）。
    /// 页码超出范围时自动钳制到最后一页。
    public func loadTablePage() async {
        let generation = connectionGeneration
        guard let config = selectedConfig, let table = openTableObject else { return }
        guard config.type.capabilities.supportsPagination else { return }
        guard let connection = await manager.getConnection(for: config.id) else {
            errorMessage = "未连接到数据库"
            return
        }
        guard isCurrentConnection(generation, configId: config.id) else { return }

        let tableExpr = Self.qualifiedName(for: table, type: config.type)
        var sql = "SELECT * FROM \(tableExpr)"
        if let order = tableOrderBy {
            let col = Self.quoteIdentifier(order.column, for: config.type)
            sql += " ORDER BY \(col) \(order.ascending ? "ASC" : "DESC")"
        }
        let offset = tablePage * tablePageSize
        sql += " LIMIT \(tablePageSize) OFFSET \(offset)"

        isLoading = true
        errorMessage = nil
        do {
            let result = try await connection.query(sql, params: nil)
            guard isCurrentConnection(generation, configId: config.id),
                  openTableObject?.id == table.id else { return }
            queryResult = result
            // 如果本页空且不是首页，回退到上一页（例如删除后）
            if result.rows.isEmpty, tablePage > 0 {
                tablePage = max(0, tablePage - 1)
                await loadTablePage()
                isLoading = false
                return
            }
            queryText = sql  // 让 SQL 编辑器可见当前浏览语句
        } catch {
            guard isCurrentConnection(generation, configId: config.id) else { return }
            errorMessage = error.localizedDescription
        }
        isLoading = false

        // 后台拉取精确行数（不阻塞页面展示）
        if tableRowCount == nil {
            Task { await refreshTableRowCount() }
        }
    }

    /// 后台执行 `SELECT COUNT(*) FROM ...` 填充 ``tableRowCount``。
    public func refreshTableRowCount() async {
        let generation = connectionGeneration
        guard let config = selectedConfig, let table = openTableObject else { return }
        guard config.type.capabilities.supportsPagination else { return }
        guard let connection = await manager.getConnection(for: config.id) else { return }
        guard isCurrentConnection(generation, configId: config.id) else { return }
        let tableExpr = Self.qualifiedName(for: table, type: config.type)
        do {
            let result = try await connection.query("SELECT COUNT(*) FROM \(tableExpr)", params: nil)
            guard isCurrentConnection(generation, configId: config.id),
                  openTableObject?.id == table.id else { return }
            if let row = result.rows.first, let first = row.first {
                switch first {
                case .integer(let v): tableRowCount = v
                case .double(let v): tableRowCount = Int(v)
                case .string(let s): tableRowCount = Int(s)
                default: break
                }
            }
        } catch {
            // 行数查询失败不影响浏览
        }
    }

    public func nextPage() async {
        tablePage += 1
        await loadTablePage()
    }

    public func prevPage() async {
        guard tablePage > 0 else { return }
        tablePage -= 1
        await loadTablePage()
    }

    public func setPageSize(_ size: Int) async {
        tablePageSize = max(1, size)
        tablePage = 0
        await loadTablePage()
    }

    /// 点击表头排序：同一列循环 升→降→关。
    public func toggleSort(column: String) async {
        if let current = tableOrderBy, current.column == column {
            if current.ascending { tableOrderBy = (column, false) }
            else { tableOrderBy = nil }
        } else {
            tableOrderBy = (column, true)
        }
        tablePage = 0
        await loadTablePage()
    }

    // MARK: - 数据编辑（变更跟踪）

    /// 暂存一个单元格修改到变更队列。
    public func stageCellChange(column: String, newValue: DatabaseValue, rowValues: [DatabaseValue], columns: [String]) {
        changeManager?.stageCellUpdate(column: column, newValue: newValue, rowValues: rowValues, columns: columns)
        // changeManager 自身的 objectWillChange 不会传导到观察本 viewModel 的视图，手动通知。
        objectWillChange.send()
    }

    /// 暂存新增行的某列值。
    public func stageInsertCell(insertId: UUID, column: String, value: DatabaseValue) {
        changeManager?.setInsertColumn(insertId: insertId, column: column, value: value)
        objectWillChange.send()
    }

    /// 新增一个空行（返回临时 id）。
    @discardableResult
    public func addRow() -> UUID? {
        guard let id = changeManager?.addInsert() else { return nil }
        objectWillChange.send()
        return id
    }

    /// 移除一个未保存的新增行。
    public func removePendingInsert(_ insertId: UUID) {
        changeManager?.removeInsert(insertId)
        objectWillChange.send()
    }

    /// 切换某行的删除标记。
    public func toggleRowDeletion(rowValues: [DatabaseValue], columns: [String]) {
        changeManager?.toggleRowDeletion(rowValues: rowValues, columns: columns)
        objectWillChange.send()
    }

    public func undoChange() {
        changeManager?.undo()
        objectWillChange.send()
    }

    public func redoChange() {
        changeManager?.redo()
        objectWillChange.send()
    }

    /// 丢弃所有未保存的单元格修改。
    public func discardChanges() {
        changeManager?.discardAll()
        objectWillChange.send()
    }

    /// 当前待提交的 SQL 语句（DELETE → INSERT → UPDATE）。
    public var pendingChangeSQL: [String] {
        guard let config = selectedConfig, let cm = changeManager else { return [] }
        return cm.generatedAllStatements(for: config.type)
    }

    /// 在事务中应用全部待提交变更，成功后清空队列并刷新当前页。
    public func saveChanges() async {
        guard let config = selectedConfig, let cm = changeManager, cm.hasChanges else { return }
        guard let connection = await manager.getConnection(for: config.id) else {
            errorMessage = "未连接到数据库"
            return
        }
        let statements = cm.generatedAllStatements(for: config.type)
        isLoading = true
        errorMessage = nil
        do {
            let tx = try await connection.beginTransaction()
            do {
                for sql in statements {
                    let affected = try await tx.execute(sql, params: nil)
                    // 按主键定位单行的 UPDATE/DELETE 命中 0 行，说明 WHERE 没匹配到目标行
                    // （如可空主键曾用 = NULL）。必须回滚并报错，不能当成保存成功清空暂存（#568）。
                    if affected == 0, Self.isRowTargetingWrite(sql) {
                        throw DatabaseError.transactionFailed("写入未命中任何行，已回滚：\(sql)")
                    }
                }
                try await tx.commit()
            } catch {
                try? await tx.rollback()
                throw error
            }
            cm.discardAll()
            objectWillChange.send()
            await loadTablePage()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// 是否为按主键定位单行的写入（UPDATE/DELETE）。这类语句命中 0 行即未匹配到目标行，
    /// 保存不能报成功（#568）。INSERT 总会新增行，不参与该判定。
    public nonisolated static func isRowTargetingWrite(_ sql: String) -> Bool {
        let head = sql.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return head.hasPrefix("UPDATE ") || head.hasPrefix("DELETE ")
    }

    /// 按方言引用单个标识符（SQLite/PG 用双引号，MySQL 用反引号）。
    public nonisolated static func quoteIdentifier(_ name: String, for type: DatabaseType) -> String {
        guard let quote = type.capabilities.identifierQuoteCharacter else { return name }
        let escaped = name.replacingOccurrences(of: String(quote), with: String(quote) + String(quote))
        return "\(quote)\(escaped)\(quote)"
    }

    /// 构造带库/schema 限定的表名（MySQL: `db`.`t`；PG: "schema"."t"；SQLite: "t"）。
    public nonisolated static func qualifiedName(for object: DatabaseObject, type: DatabaseType) -> String {
        func q(_ s: String) -> String { quoteIdentifier(s, for: type) }
        switch type {
        case .mysql:
            if let db = object.database, !db.isEmpty { return "\(q(db)).\(q(object.name))" }
            return q(object.name)
        case .postgresql:
            if let schema = object.schema, !schema.isEmpty { return "\(q(schema)).\(q(object.name))" }
            return q(object.name)
        case .sqlite, .redis:
            return q(object.name)
        }
    }
    
    /// 加载 SQLite 表列表
    public func loadSQLiteTables() async {
        guard let config = selectedConfig, config.type == .sqlite else { return }
        let configID = config.id
        guard let connection = await manager.getConnection(for: configID) else {
            // 连接建立失败时清掉旧表，避免继续显示上一个库的表。
            guard selectedConfig?.id == configID else { return }
            sqliteTables = []
            selectedSQLiteTable = nil
            return
        }
        do {
            let result = try await connection.query("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;", params: nil)
            let names = result.rows.compactMap { row -> String? in
                if let first = row.first {
                    switch first {
                    case .string(let s): return s
                    default: return first.description
                    }
                }
                return nil
            }
            // 查询期间切换了数据库：结果属于旧连接，不能写进当前详情页。
            guard selectedConfig?.id == configID else { return }
            sqliteTables = names
            if let selectedSQLiteTable, !names.contains(selectedSQLiteTable) {
                self.selectedSQLiteTable = nil
            }
        } catch {
            guard selectedConfig?.id == configID else { return }
            errorMessage = error.localizedDescription
        }
    }
    
    /// 打开指定 SQLite 表
    public func openSQLiteTable(_ name: String) async {
        selectedSQLiteTable = name
        queryText = "SELECT * FROM \(quotedSQLiteIdentifier(name)) LIMIT 50;"
        await executeQuery()
    }

    private func quotedSQLiteIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
    
    private func initDemoData(configId: UUID) async throws {
        guard let connection = await manager.getConnection(for: configId) else { return }
        _ = try await connection.execute("CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, email TEXT)", params: nil)
        _ = try await connection.execute("INSERT INTO users (name, email) VALUES (?, ?)", params: [.string("Alice"), .string("alice@example.com")])
        _ = try await connection.execute("INSERT INTO users (name, email) VALUES (?, ?)", params: [.string("Bob"), .string("bob@example.com")])
    }
}

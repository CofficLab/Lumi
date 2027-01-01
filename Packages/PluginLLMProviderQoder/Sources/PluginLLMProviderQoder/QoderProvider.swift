import Foundation
import KitLLM

private final class QoderParserHolder: @unchecked Sendable {
    var parser = QoderStreamParser()
}

/// 把 Qoder 中国版 CLI（`qoderclicn`）包装成 Lumi 的标准 LLM 供应商。
///
/// 复用 Qoder 中国站订阅额度（PAT 鉴权）。工具权限由设置页档位控制（默认纯聊天隔离），
/// 工具均由 Qoder CLI 内部执行，不反向挂载 Lumi 工具，因此 `LLMResponse.toolCalls` 恒为空，
/// 外层 AgentLoop 会像 DeepSeek 等纯文本供应商一样直接结束回合渲染气泡。
@MainActor
public final class QoderProvider: SuperLLMProvider, LLMStreamingProviding {
    public static let providerIDConstant = "qoder"
    public static let apiKeyStorageKeyValue = "DevAssistant_ApiKey_Qoder"

    public let providerID = QoderProvider.providerIDConstant
    public let providerInfo: LLMProviderInfo

    public private(set) var availableModels: [LLMModelInfo]
    public var usesRemoteModelList: Bool { true }
    public private(set) var lastModelSyncDate: Date?

    let settingsStore: QoderSettingsStore
    private let sessionStore = QoderSessionStore()
    private let customEnvironment: [String: String]?
    /// 由装配插件注入：返回 Lumi 当前项目目录（非工具档位不会调用）。
    var projectPathProvider: (@MainActor () -> String?)?

    public convenience init() {
        self.init(settingsStore: QoderSettingsStore(), environmentOverride: nil)
    }

    init(
        settingsStore: QoderSettingsStore,
        environmentOverride: [String: String]? = nil
    ) {
        let baselineModels = Self.baselineModelIDs.map { Self.makeModelInfo(id: $0) }
        self.settingsStore = settingsStore
        self.customEnvironment = environmentOverride
        self.availableModels = baselineModels
        self.providerInfo = LLMProviderInfo(
            id: Self.providerIDConstant,
            displayName: "Qoder",
            description: "复用 Qoder 中国站订阅额度（PAT 鉴权）。选中 Qoder 模型后，点聊天工具栏上的 Qoder 按钮打开配置弹层创建并保存 PAT（有效期 1 天～1 年，无权限勾选项，过期需重新生成），并可切换纯聊天 / 只读工具 / 完整 Agent 档位。",
            defaultModel: "Auto",
            models: baselineModels,
            isLocal: false,
            websiteURL: QoderCLILocator.patPageURL,
            providerType: .cloudService,
            apiFormat: .openAI,
            apiKeyStorageKey: Self.apiKeyStorageKeyValue,
            recommendedUtilityModel: "Qwen3.8-Flash",
            executionMode: .externalAgent
        )
    }

    public var apiKeyStorageKey: String { Self.apiKeyStorageKeyValue }

    public func hasApiKey() -> Bool {
        VendorAPIKeyTools.has(storageKey: apiKeyStorageKey)
    }

    public func getApiKey() -> String {
        VendorAPIKeyTools.get(storageKey: apiKeyStorageKey)
    }

    public func resolveAPIKey() throws -> String {
        try VendorAPIKeyTools.resolve(storageKey: apiKeyStorageKey, displayName: providerInfo.displayName)
    }

    public func setApiKey(_ apiKey: String) {
        VendorAPIKeyTools.set(apiKey, storageKey: apiKeyStorageKey)
    }

    public func setApiKeyReportingErrors(_ apiKey: String) throws {
        try VendorAPIKeyTools.setReportingErrors(apiKey, storageKey: apiKeyStorageKey)
    }

    public func removeApiKey() {
        VendorAPIKeyTools.remove(storageKey: apiKeyStorageKey)
    }

    public func resolvedCLIPath() -> String? {
        QoderCLILocator.locate(customPath: settingsStore.customCLIPath)
    }

    public func refreshModels() async throws {
        guard let cliPath = try resolveCLICheckingOverride() else {
            throw QoderProviderError.cliNotInstalled
        }
        let env = makeEnvironment(pat: try? resolveAPIKey())
        let cwd = Self.temporaryWorkingDirectory()
        defer { try? FileManager.default.removeItem(at: cwd) }
        let result = try await QoderCLIRunner.run(
            executablePath: cliPath,
            arguments: ["--list-models"],
            environment: env,
            workingDirectory: cwd,
            timeoutSeconds: 45
        )
        guard result.exitStatus == 0 else {
            if QoderStreamParser.looksLikeAuthFailure(result.stderr) {
                throw QoderProviderError.authenticationFailed
            }
            throw QoderProviderError.cliExited(status: result.exitStatus, detail: result.stderr)
        }
        let ids = QoderCLILocator.parseModelsListOutput(result.stdout)
        guard !ids.isEmpty else {
            throw VendorAPIError.requestFailed("Qoder 模型列表返回为空，保留现有模型池")
        }
        let previous = Dictionary(uniqueKeysWithValues: availableModels.map { ($0.id, $0) })
        availableModels = ids.map { id in
            if let old = previous[id] { return old }
            return Self.makeModelInfo(id: id)
        }
        lastModelSyncDate = Date()
    }

    public func complete(_ request: LLMRequest) async throws -> LLMResponse {
        // 非流式 complete 在 Lumi 中常用于标题生成、上下文摘要等辅助任务：
        // 一律无状态单轮执行，绝不污染交互会话的 --resume 状态。
        let history = Self.historyTurns(from: request.messages)
        let prompt = QoderSessionCoordinator.flattenHistoryPrompt(history)
        guard let prompt, !prompt.isEmpty else { throw QoderProviderError.emptyPrompt }
        let plan = QoderTurnPlan(
            sessionID: UUID().uuidString.lowercased(),
            resume: false,
            noPersistence: true,
            prompt: prompt,
            syncedUserTurns: history.filter(\.isUser).map(\.text),
            contextKey: ""
        )
        return try await runPlan(
            plan,
            request: request,
            model: resolvedModelName(request),
            systemPrompt: Self.systemPrompt(from: request.messages),
            workingDirectory: Self.isolatedWorkingDirectory(conversationID: nil),
            removeWorkingDirectoryOnExit: true,
            toolMode: .chatOnly
        )
    }

    public func streamComplete(
        _ request: LLMRequest,
        onChunk: @escaping @Sendable (LLMStreamChunk) async -> Void
    ) async throws -> LLMResponse {
        let mode = settingsStore.toolMode
        let projectPath = mode == .chatOnly ? nil : projectPathProvider?()
        let cwdResolution = Self.resolveWorkingDirectory(
            toolMode: mode,
            projectPath: projectPath,
            conversationID: request.conversationID
        )
        let contextKey = "\(mode.rawValue)|\(cwdResolution.url.path)"

        let history = Self.historyTurns(from: request.messages)
        let systemPrompt = Self.systemPrompt(from: request.messages)
        let existing = await sessionStore.state(for: request.conversationID)
        guard let plan = QoderSessionCoordinator.makePlan(
            systemPrompt: systemPrompt,
            history: history,
            existing: existing,
            contextKey: contextKey
        ) else {
            throw QoderProviderError.emptyPrompt
        }

        do {
            try FileManager.default.createDirectory(at: cwdResolution.url, withIntermediateDirectories: true)
            if cwdResolution.usedFallback {
                await onChunk(LLMStreamChunk(reasoningContent: "\n\n[提示] 未获取到 Lumi 当前打开的项目目录，已回退到隔离工作目录运行；若需读写项目文件，请先在 Lumi 中打开项目。\n"))
            }
            let response = try await runPlan(
                plan,
                request: request,
                model: resolvedModelName(request),
                systemPrompt: systemPrompt,
                workingDirectory: cwdResolution.url,
                removeWorkingDirectoryOnExit: false,
                toolMode: mode,
                onChunk: onChunk
            )
            // 以 CLI 实际返回的 session_id 为准提交状态，只有成功才推进已同步游标。
            let committedSessionID = response.responseID.flatMap { $0.isEmpty ? nil : $0 } ?? plan.sessionID
            await sessionStore.commit(
                conversationID: request.conversationID,
                state: QoderSessionState(
                    sessionID: committedSessionID,
                    syncedUserTurns: plan.syncedUserTurns,
                    systemPrompt: systemPrompt,
                    contextKey: contextKey
                )
            )
            return response
        } catch {
            // 失败/取消时 CLI 可能已把本轮 user 写入本地 session 文件，作废绑定，
            // 下次请求用全新无状态会话重灌完整上下文，避免重复发送同一轮。
            await sessionStore.invalidate(conversationID: request.conversationID)
            throw error
        }
    }

    private func runPlan(
        _ plan: QoderTurnPlan,
        request: LLMRequest,
        model: String,
        systemPrompt: String?,
        workingDirectory cwd: URL,
        removeWorkingDirectoryOnExit: Bool,
        toolMode: QoderToolMode,
        onChunk: @escaping @Sendable (LLMStreamChunk) async -> Void = { _ in }
    ) async throws -> LLMResponse {
        guard let cliPath = try resolveCLICheckingOverride() else {
            throw QoderProviderError.cliNotInstalled
        }
        let pat = try resolveAPIKey()
        let env = makeEnvironment(pat: pat)
        let arguments = QoderSessionCoordinator.buildArguments(
            plan: plan,
            model: model,
            systemPrompt: systemPrompt,
            reasoningOff: request.reasoningOff,
            reasoningEffort: request.reasoningEffort,
            toolMode: toolMode
        )
        defer {
            if removeWorkingDirectoryOnExit {
                try? FileManager.default.removeItem(at: cwd)
            }
        }
        let holder = QoderParserHolder()

        let runResult = try await QoderCLIRunner.run(
            executablePath: cliPath,
            arguments: arguments,
            environment: env,
            workingDirectory: cwd,
            timeoutSeconds: 600
        ) { line in
            let chunks = holder.parser.ingest(line: line)
            for chunk in chunks {
                await onChunk(chunk)
            }
        }
        return try holder.parser.finalResponse(
            model: model,
            exitStatus: runResult.exitStatus,
            stderr: runResult.stderr,
            stdout: runResult.stdout
        )
    }

    private func resolveCLICheckingOverride() throws -> String? {
        let custom = settingsStore.customCLIPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            guard FileManager.default.isExecutableFile(atPath: custom) else {
                throw QoderProviderError.invalidCLIPath(custom)
            }
            return custom
        }
        return QoderCLILocator.locate(customPath: nil)
    }

    private func makeEnvironment(pat: String?) -> [String: String] {
        var env = customEnvironment ?? ProcessInfo.processInfo.environment
        if env["PATH"]?.isEmpty ?? true {
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        }
        env["HOME"] = NSHomeDirectory()
        // PAT 与 Service Account Key 互斥，避免继承终端环境造成鉴权冲突。
        env.removeValue(forKey: "QODERCN_SERVICE_ACCOUNT_KEY")
        if let pat, !pat.isEmpty {
            env["QODERCN_PERSONAL_ACCESS_TOKEN"] = pat
        } else {
            env.removeValue(forKey: "QODERCN_PERSONAL_ACCESS_TOKEN")
        }
        return env
    }

    private func resolvedModelName(_ request: LLMRequest) -> String {
        if let model = request.model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            return model
        }
        return providerInfo.defaultModel
    }

    static func systemPrompt(from messages: [LLMMessage]) -> String? {
        let parts = messages
            .filter { $0.role == .system }
            .map { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    static func historyTurns(from messages: [LLMMessage]) -> [QoderHistoryTurn] {
        messages.compactMap { msg in
            guard !msg.isError, msg.role == .user || msg.role == .assistant else { return nil }
            let text = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return QoderHistoryTurn(isUser: msg.role == .user, text: text)
        }
    }

    static func resolveWorkingDirectory(
        toolMode: QoderToolMode,
        projectPath: String?,
        conversationID: UUID?,
        fileManager: FileManager = .default
    ) -> (url: URL, usedFallback: Bool) {
        if toolMode != .chatOnly,
           let raw = projectPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            let url = URL(fileURLWithPath: raw, isDirectory: true).standardizedFileURL
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return (url, false)
            }
        }
        return (isolatedWorkingDirectory(conversationID: conversationID), toolMode != .chatOnly)
    }

    private static func isolatedWorkingDirectory(conversationID: UUID?) -> URL {
        if let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let root = base.appendingPathComponent("Lumi/QoderWorkspace", isDirectory: true)
            if let conversationID {
                return root.appendingPathComponent(conversationID.uuidString.lowercased(), isDirectory: true)
            }
            return root.appendingPathComponent("oneshot-\(UUID().uuidString.lowercased())", isDirectory: true)
        }
        return temporaryWorkingDirectory()
    }

    private static func temporaryWorkingDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiQoderCLI-\(UUID().uuidString)", isDirectory: true)
    }

    private static func makeModelInfo(id: String) -> LLMModelInfo {
        LLMModelInfo(
            id: id,
            displayName: id,
            contextWindowSize: nil,
            supportsStreaming: true,
            supportsVision: false,
            supportsTools: false,
            reasoning: LLMReasoningCapability(
                supportedEfforts: ["low", "medium", "high", "xhigh", "max"],
                offStrategy: .disableThinkingParameter
            )
        )
    }

    private static let baselineModelIDs = [
        "Auto",
        "Qwen4-Max",
        "Qwen3.8-Max",
        "Qwen3.8-Flash",
        "MiniMax-M4",
        "Step-5",
        "DeepSeek-V4-Pro",
        "DeepSeek-Flash",
        "GLM-5.4",
        "GLM-5.3",
        "GLM-5.3-Flash",
        "Kimi-K3.1-Pro",
        "Kimi-K3.2-Flash",
        "MiniMax-M3.1-Flash",
        "MiMo-V2.6-Pro",
    ]
}

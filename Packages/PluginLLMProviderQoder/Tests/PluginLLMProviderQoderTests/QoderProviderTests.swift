import Foundation
import Testing
import KernelCore
import ProviderLLMManager
import ProviderChatSection
import KitLLM
@testable import PluginLLMProviderQoder

@MainActor
struct QoderProviderTests {

    // MARK: - 流式解析

    private func sampleNDJSON() -> String {
        let session = "6dee61d1-f0fb-40e1-b3c6-dbb6f9d7ade0"
        return """
        {"type":"system","subtype":"init","session_id":"\(session)","tools":["ImageUnderstand"],"mcp_servers":[]}
        {"type":"stream_event","event":{"type":"message_start","message":{"model":"qfmodel"}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"thinking"}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"先想一下"}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"再回答"}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_stop","index":0},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"OK"}},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"，搞定了"}},"session_id":"\(session)"}
        {"type":"assistant","message":{"model":"qfmodel","content":[{"type":"thinking","thinking":"先想一下再回答"},{"type":"text","text":"OK，搞定了"}]},"session_id":"\(session)"}
        {"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"input_tokens":0,"output_tokens":0,"credits":0.026}},"session_id":"\(session)"}
        {"type":"result","subtype":"success","is_error":false,"result":"OK，搞定了","session_id":"\(session)","stop_reason":"end_turn","total_credits":0.026,"modelUsage":{"qfmodel":{"inputTokens":0,"outputTokens":0,"credits":0.026}}}
        """
    }

    @Test("增量流式事件累加正文与思考且忽略全量 assistant 重复文本")
    func parserStreamsWithoutDuplication() throws {
        var parser = QoderStreamParser()
        var streamedText = ""
        var streamedReasoning = ""
        for line in sampleNDJSON().split(separator: "\n") {
            for chunk in parser.ingest(line: String(line)) {
                streamedText += chunk.content ?? ""
                streamedReasoning += chunk.reasoningContent ?? ""
            }
        }
        #expect(streamedText == "OK，搞定了")
        #expect(streamedReasoning == "先想一下再回答")
        #expect(parser.totalCredits == 0.026)

        let response = try parser.finalResponse(model: "Qwen3.8-Flash", exitStatus: 0, stderr: "")
        #expect(response.content == "OK，搞定了")
        #expect(response.reasoningContent == "先想一下再回答")
        #expect(response.toolCalls == nil)
        #expect(response.inputTokenCount == nil)
        #expect(response.outputTokenCount == nil)
        #expect(response.stopReason == "end_turn")
        #expect(response.responseID == "6dee61d1-f0fb-40e1-b3c6-dbb6f9d7ade0")
        #expect(response.rawResponseJSON?.contains("total_credits") == true)
    }

    @Test("未开启增量或只有全量 assistant 时仍能得到正文")
    func parserFallsBackToResultOrAssistantText() throws {
        var parser = QoderStreamParser()
        let lines = [
            "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"兜底正文\"}]}}",
            "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"兜底正文\",\"session_id\":\"s1\"}",
        ]
        for line in lines {
            #expect(parser.ingest(line: line).isEmpty)
        }
        let response = try parser.finalResponse(model: "Auto", exitStatus: 0, stderr: "")
        #expect(response.content == "兜底正文")
        #expect(response.reasoningContent == nil)
        #expect(response.responseID == "s1")
    }

    @Test("非 JSON 噪声行被安全忽略且纯文本响应不触发工具调用")
    func parserIgnoresNoise() {
        var parser = QoderStreamParser()
        #expect(parser.ingest(line: "").isEmpty)
        #expect(parser.ingest(line: "node warning: something happened").isEmpty)
        #expect(parser.ingest(line: "{not-json").isEmpty)
    }

    @Test("PAT 被服务端拒绝时报认证失败并提示重新生成")
    func parserMapsRejectedPATToAuthError() {
        let parser = QoderStreamParser()
        let stderr = "Failed to authenticate: The QODERCN_PERSONAL_ACCESS_TOKEN environment variable contains a token that was rejected."
        do {
            _ = try parser.finalResponse(model: "Auto", exitStatus: 1, stderr: stderr)
            #expect(Bool(false), "预期抛出认证错误")
        } catch let error as QoderProviderError {
            guard case .authenticationFailed = error else {
                Issue.record("期望 authenticationFailed，实际 \(error)")
                return
            }
            #expect(error.localizedDescription.contains("重新生成 PAT"))
        } catch {
            Issue.record("错误类型不符：\(error)")
        }
    }

    @Test("result 标记 is_error 时抛上游失败而不是空成功")
    func parserRejectsResultErrorPayload() {
        var parser = QoderStreamParser()
        _ = parser.ingest(line: "{\"type\":\"result\",\"subtype\":\"error_during_execution\",\"is_error\":true,\"result\":\"quota exceeded\"}")
        do {
            _ = try parser.finalResponse(model: "Auto", exitStatus: 1, stderr: "")
            #expect(Bool(false), "预期抛出上游错误")
        } catch let error as QoderProviderError {
            guard case .upstreamFailure(let detail) = error else {
                Issue.record("期望 upstreamFailure，实际 \(error)")
                return
            }
            #expect(detail.contains("quota exceeded"))
        } catch {
            Issue.record("错误类型不符：\(error)")
        }
    }

    @Test("退出码 0 但缺 result 且无已收正文时仍抛 missingResult 并附带 stdout 尾部诊断")
    func parserRejectsMissingResult() throws {
        let parser = QoderStreamParser()
        do {
            _ = try parser.finalResponse(model: "Auto", exitStatus: 0, stderr: "boom")
            Issue.record("预期抛出缺少结果错误")
        } catch let error as QoderProviderError {
            guard case .missingResult = error else {
                Issue.record("期望 missingResult，实际 \(error)")
                return
            }
        } catch {
            Issue.record("错误类型不符：\(error)")
        }

        var withStdout = QoderStreamParser()
        _ = withStdout.ingest(line: "{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"s-x\"}")
        let truncatedTail = "{\"type\":\"result\",\"subtype\":\"suc"
        do {
            _ = try withStdout.finalResponse(
                model: "Auto",
                exitStatus: 0,
                stderr: "",
                stdout: "{\"type\":\"system\",\"subtype\":\"init\"}\n\(truncatedTail)\n"
            )
            Issue.record("预期抛出缺少结果错误")
        } catch let error as QoderProviderError {
            let message = try #require(error.errorDescription)
            #expect(message.contains("stdout 尾部"), "缺少 result 错误须包含 stdout 尾部诊断，实际：\(message)")
            #expect(message.contains("{\"type\":\"result\""), "诊断须展示被截断的尾部行，实际：\(message)")
            #expect(!message.contains("未知错误（无错误输出）"))
        } catch {
            Issue.record("错误类型不符：\(error)")
        }
    }

    // MARK: - 多轮会话计划与 CLI 参数

    @Test("首轮使用新 session-id 持久化会话且禁用工具参数在末尾")
    func sessionPlanFirstTurnArguments() throws {
        let plan = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: "你是 Lumi 助手",
            history: [QoderHistoryTurn(isUser: true, text: "第一句")],
            existing: nil,
            newSessionID: "fixed-uuid-1"
        ))
        #expect(!plan.resume)
        #expect(!plan.noPersistence)
        #expect(plan.prompt == "第一句")

        let args = QoderSessionCoordinator.buildArguments(
            plan: plan,
            model: "Qwen3.8-Flash",
            systemPrompt: "你是 Lumi 助手",
            reasoningOff: true,
            reasoningEffort: nil
        )
        #expect(Array(args.suffix(2)) == ["--tools", ""])
        #expect(args.contains("--strict-mcp-config"))
        #expect(args.contains("--setting-sources"))
        #expect(args.contains("--system-prompt"))
        #expect(args.contains("--thinking"))
        #expect(args.contains("disabled"))
        #expect(!args.contains("--reasoning-effort"))
        if let idx = args.firstIndex(of: "--session-id") {
            #expect(args[idx + 1] == "fixed-uuid-1")
        } else {
            Issue.record("缺少 --session-id")
        }
    }

    @Test("第二轮前缀匹配走 --resume 且只发送新增用户消息")
    func sessionPlanResumeOnlySendsDelta() throws {
        let existing = QoderSessionState(sessionID: "sess-1", syncedUserTurns: ["第一句"], systemPrompt: "sys")
        let plan = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: "sys",
            history: [
                QoderHistoryTurn(isUser: true, text: "第一句"),
                QoderHistoryTurn(isUser: false, text: "第一句回答"),
                QoderHistoryTurn(isUser: true, text: "第二句"),
            ],
            existing: existing
        ))
        #expect(plan.resume)
        #expect(!plan.noPersistence)
        #expect(plan.prompt == "第二句")

        let args = QoderSessionCoordinator.buildArguments(
            plan: plan, model: "Auto", systemPrompt: "sys", reasoningOff: false, reasoningEffort: "high"
        )
        #expect(args.contains("--resume"))
        #expect(!args.contains("--session-id"))
        #expect(args.contains("high"))
        #expect(Array(args.suffix(2)) == ["--tools", ""])
    }

    @Test("历史被压缩或 systemPrompt 改变时新建可续接会话重灌上下文")
    func sessionPlanFallsBackOnPrefixMismatch() throws {
        let existing = QoderSessionState(sessionID: "sess-1", syncedUserTurns: ["原始第一句"], systemPrompt: "sys")
        let plan = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: "sys",
            history: [
                QoderHistoryTurn(isUser: true, text: "压缩后的摘要"),
                QoderHistoryTurn(isUser: false, text: "摘要对应的回答"),
                QoderHistoryTurn(isUser: true, text: "最新问题"),
            ],
            existing: existing,
            newSessionID: "fresh-uuid"
        ))
        #expect(!plan.resume)
        #expect(!plan.noPersistence)
        #expect(plan.sessionID == "fresh-uuid")
        #expect(plan.prompt.contains("压缩后的摘要"))
        #expect(plan.prompt.contains("最新问题"))
        #expect(!plan.prompt.contains("原始第一句"))

        let changedSystem = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: "新系统提示",
            history: [QoderHistoryTurn(isUser: true, text: "原始第一句"), QoderHistoryTurn(isUser: true, text: "追加")],
            existing: existing,
            newSessionID: "sys-change-uuid"
        ))
        #expect(!changedSystem.noPersistence)
        #expect(changedSystem.sessionID == "sys-change-uuid")
    }

    @Test("没有新增用户消息（重生成）时新建可续接会话而非复用旧 session 空问")
    func sessionPlanRegenerateUsesFreshReplay() throws {
        let existing = QoderSessionState(sessionID: "sess-1", syncedUserTurns: ["同一句话"], systemPrompt: nil)
        let plan = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: nil,
            history: [QoderHistoryTurn(isUser: true, text: "同一句话")],
            existing: existing,
            newSessionID: "regen-uuid"
        ))
        #expect(!plan.noPersistence)
        #expect(!plan.resume)
        #expect(plan.sessionID == "regen-uuid")
        #expect(plan.prompt == "同一句话")
    }

    // MARK: - 路线 A 工具档位与项目目录

    @Test("三档工具权限映射到预期 permission-mode 且 --tools 恒在末尾")
    func toolModesMapToPermissionAndTrailingToolsArguments() {
        let plan = QoderTurnPlan(
            sessionID: "s-mode",
            resume: false,
            noPersistence: false,
            prompt: "查一下状态",
            syncedUserTurns: ["查一下状态"],
            contextKey: ""
        )
        let chatArgs = QoderSessionCoordinator.buildArguments(
            plan: plan, model: "Auto", systemPrompt: nil, reasoningOff: true, reasoningEffort: nil, toolMode: .chatOnly
        )
        #expect(Array(chatArgs.suffix(2)) == ["--tools", ""])
        if let idx = chatArgs.firstIndex(of: "--permission-mode") {
            #expect(chatArgs[idx + 1] == "default")
        } else {
            Issue.record("缺少 --permission-mode")
        }
        #expect(!chatArgs.contains("--allowed-tools"))

        let readArgs = QoderSessionCoordinator.buildArguments(
            plan: plan, model: "Auto", systemPrompt: nil, reasoningOff: true, reasoningEffort: nil, toolMode: .readOnly
        )
        #expect(Array(readArgs.suffix(2)) == ["--tools", "Read,Glob,Grep,Bash"])
        if let modeIdx = readArgs.firstIndex(of: "--permission-mode") {
            #expect(readArgs[modeIdx + 1] == "dont_ask")
        } else {
            Issue.record("只读档缺少 --permission-mode")
        }
        if let allowedIdx = readArgs.firstIndex(of: "--allowed-tools") {
            let rules = readArgs[allowedIdx + 1]
            #expect(rules.contains("Bash(git status:*)"))
            #expect(rules.contains("Bash(git diff:*)"))
            #expect(!rules.contains("Bash(git branch:*)"))
            #expect(!rules.contains("Bash(git push"))
            #expect(allowedIdx < readArgs.count - 2)
        } else {
            Issue.record("只读档缺少 --allowed-tools")
        }
        #expect(readArgs.contains("--strict-mcp-config"))

        let fullArgs = QoderSessionCoordinator.buildArguments(
            plan: plan, model: "Auto", systemPrompt: nil, reasoningOff: false, reasoningEffort: nil, toolMode: .fullAgent
        )
        #expect(Array(fullArgs.suffix(2)) == ["--tools", "default"])
        if let modeIdx = fullArgs.firstIndex(of: "--permission-mode") {
            #expect(fullArgs[modeIdx + 1] == "auto")
        } else {
            Issue.record("完整档缺少 --permission-mode")
        }
        #expect(!fullArgs.contains("--allowed-tools"))
        #expect(fullArgs.contains("--strict-mcp-config"))
    }

    @Test("工具档位在隔离 UserDefaults 中持久化且默认纯聊天")
    func settingsStorePersistsToolMode() {
        let suite = "QoderToolModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)
        defer { defaults?.removePersistentDomain(forName: suite) }
        guard let defaults else { return }

        let store = QoderSettingsStore(defaults: defaults)
        #expect(store.toolMode == .chatOnly)
        store.toolMode = .readOnly
        #expect(QoderSettingsStore(defaults: defaults).toolMode == .readOnly)
        store.toolMode = .fullAgent
        #expect(QoderSettingsStore(defaults: defaults).toolMode == .fullAgent)
        store.toolMode = .chatOnly
        #expect(QoderSettingsStore(defaults: defaults).toolMode == .chatOnly)
    }

    @Test("切换工具档位或工作目录使 contextKey 变化并重开新会话，随后可继续 resume")
    func sessionContextKeySwitchStartsFreshSessionAndResumesNext() throws {
        let existing = QoderSessionState(
            sessionID: "sess-old",
            syncedUserTurns: ["第一句"],
            systemPrompt: "sys",
            contextKey: "chatOnly|/iso"
        )
        let history = [
            QoderHistoryTurn(isUser: true, text: "第一句"),
            QoderHistoryTurn(isUser: false, text: "第一句回答"),
            QoderHistoryTurn(isUser: true, text: "看看改了什么"),
        ]
        let fresh = try #require(QoderSessionCoordinator.makePlan(
            systemPrompt: "sys",
            history: history,
            existing: existing,
            contextKey: "readOnly|/proj",
            newSessionID: "sess-new"
        ))
        #expect(!fresh.resume)
        #expect(!fresh.noPersistence)
        #expect(fresh.sessionID == "sess-new")
        #expect(fresh.prompt.contains("第一句"))
        #expect(fresh.contextKey == "readOnly|/proj")

        let afterSwitch = QoderSessionCoordinator.makePlan(
            systemPrompt: "sys",
            history: history + [QoderHistoryTurn(isUser: false, text: "改了 a.txt"), QoderHistoryTurn(isUser: true, text: "再细看")],
            existing: QoderSessionState(
                sessionID: fresh.sessionID,
                syncedUserTurns: fresh.syncedUserTurns,
                systemPrompt: "sys",
                contextKey: fresh.contextKey
            ),
            contextKey: "readOnly|/proj"
        )
        #expect(afterSwitch?.resume == true)
        #expect(afterSwitch?.sessionID == "sess-new")
        #expect(afterSwitch?.prompt == "再细看")
    }

    @Test("只读与完整档使用存在的项目目录，纯聊天或缺失目录时使用隔离目录")
    func workingDirectoryResolutionHonorsToolModeAndFallback() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QoderCwdTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("plain.txt")
        try "x".write(to: fileURL, atomically: true, encoding: .utf8)
        let convID = UUID()

        let chatCwd = QoderProvider.resolveWorkingDirectory(toolMode: .chatOnly, projectPath: dir.path, conversationID: convID)
        #expect(chatCwd.usedFallback == false)
        #expect(chatCwd.url.path != dir.path)
        #expect(chatCwd.url.path.contains("Lumi/QoderWorkspace"))

        let readCwd = QoderProvider.resolveWorkingDirectory(toolMode: .readOnly, projectPath: dir.path, conversationID: convID)
        #expect(readCwd.usedFallback == false)
        #expect(readCwd.url.path == dir.standardizedFileURL.path)

        let missingCwd = QoderProvider.resolveWorkingDirectory(toolMode: .fullAgent, projectPath: dir.path + "/not-exist", conversationID: convID)
        #expect(missingCwd.usedFallback == true)
        #expect(missingCwd.url.path.contains("Lumi/QoderWorkspace"))

        let fileAsDirCwd = QoderProvider.resolveWorkingDirectory(toolMode: .readOnly, projectPath: fileURL.path, conversationID: convID)
        #expect(fileAsDirCwd.usedFallback == true)
    }

    @Test("工具调用按 id 去重推送思考预览进度且不污染最终正文与思考")
    func toolProgressDoesNotPolluteFinalResponse() throws {
        var parser = QoderStreamParser()
        let lines = [
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"思考\"}}}",
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"先查一下\"}}}",
            "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"先查一下\"},{\"type\":\"tool_use\",\"id\":\"call_1\",\"name\":\"Bash\",\"input\":{\"command\":\"git status --short\\n\"}},{\"type\":\"tool_use\",\"id\":\"call_2\",\"name\":\"Read\",\"input\":{\"file_path\":\"/tmp/a.txt\"}}]}}",
            "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"call_1\",\"name\":\"Bash\",\"input\":{\"command\":\"git status --short\"}}]}}",
            "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"最终回答\",\"session_id\":\"sess-tools\"}",
        ]
        var streamedText = ""
        var streamedReasoning = ""
        var progressChunks: [LLMStreamChunk] = []
        for line in lines {
            for chunk in parser.ingest(line: line) {
                streamedText += chunk.content ?? ""
                if let r = chunk.reasoningContent, r.contains("[工具]") {
                    progressChunks.append(chunk)
                } else {
                    streamedReasoning += chunk.reasoningContent ?? ""
                }
                #expect(chunk.toolCalls == nil)
            }
        }
        #expect(progressChunks.count == 2)
        #expect(progressChunks[0].reasoningContent?.contains("Bash: git status --short") == true)
        #expect(progressChunks[0].content == nil)
        #expect(progressChunks[1].reasoningContent?.contains("Read: /tmp/a.txt") == true)
        #expect(streamedText == "先查一下")
        #expect(streamedReasoning == "思考")

        let response = try parser.finalResponse(model: "Auto", exitStatus: 0, stderr: "")
        #expect(response.content == "先查一下")
        #expect(response.reasoningContent == "思考")
        #expect(response.toolCalls == nil)
        #expect(response.responseID == "sess-tools")
    }

    // MARK: - CLI 路径与模型列表解析

    @Test("模型列表文本解析去表头、空行与重复项")
    func locatorParsesModelList() {
        let output = "MODEL\nAuto\nQwen3.8-Flash\n\nQwen3.8-Flash\nDeepSeek-V4-Pro\n"
        #expect(QoderCLILocator.parseModelsListOutput(output) == ["Auto", "Qwen3.8-Flash", "DeepSeek-V4-Pro"])
    }

    @Test("自定义路径存在且可执行时优先，非法路径不误用国际版 qodercli")
    func locatorCustomPathAndInternationalGuard() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QoderLocatorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cnBin = dir.appendingPathComponent("qoderclicn")
        try "#!/bin/sh\n".write(to: cnBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cnBin.path)

        let intlBin = dir.appendingPathComponent("qodercli")
        try "#!/bin/sh\n".write(to: intlBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: intlBin.path)

        #expect(QoderCLILocator.locate(
            customPath: cnBin.path,
            environment: ["PATH": dir.path],
            homeDirectory: dir.path
        ) == cnBin.path)

        // 自定义路径指向不可执行文件时不回退（由上层给出明确 invalidCLIPath 报错）
        #expect(QoderCLILocator.locate(
            customPath: "/nonexistent/qoderclicn",
            environment: ["PATH": dir.path],
            homeDirectory: dir.path
        ) == nil)

        // 未配置自定义路径时，PATH 只有国际版 qodercli 也绝不选中
        let intlOnlyDir = dir.appendingPathComponent("intl-only")
        try FileManager.default.createDirectory(at: intlOnlyDir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: intlBin, to: intlOnlyDir.appendingPathComponent("qodercli"))
        #expect(QoderCLILocator.locate(
            customPath: nil,
            environment: ["PATH": intlOnlyDir.path],
            homeDirectory: intlOnlyDir.path
        ) == nil)
        // 同一 PATH 下若存在中国版 qoderclicn 则正常命中
        #expect(QoderCLILocator.locate(
            customPath: nil,
            environment: ["PATH": intlOnlyDir.path + ":\(dir.path)"],
            homeDirectory: intlOnlyDir.path
        ) == cnBin.path)
    }

    // MARK: - 插件注册与钥匙串隔离

    @Test("onBoot 把 Qoder 供应商注册进管理器并支持注销")
    func pluginRegistersAndUnregistersProvider() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)
        let chat = DefaultChatSectionProviding()
        try kernel.registerProvider((any ChatSectionProviding).self, chat)

        let plugin = QoderProviderPlugin()
        try plugin.onBoot(kernel: kernel)
        defer { try? plugin.onShutdown(kernel: kernel) }

        let barItemID = "\(plugin.id).chat-toolbar"
        #expect(chat.barItems.map(\.id) == [barItemID])
        #expect(chat.barItems.first?.placement == .toolbarTrailing)

        #expect(manager.providerCount == 1)
        let registered = try #require(manager.provider(id: "qoder"))
        #expect(registered.providerInfo.displayName == "Qoder")
        #expect(registered.providerInfo.isLocal == false)
        #expect(registered.providerInfo.apiKeyStorageKey == "DevAssistant_ApiKey_Qoder")
        #expect(registered.availableModels.contains { $0.id == "Qwen3.8-Flash" })
        #expect(registered.availableModels.allSatisfy { !$0.supportsTools })
        #expect(registered.usesRemoteModelList)
        #expect(registered is any LLMStreamingProviding)

        try plugin.onShutdown(kernel: kernel)
        #expect(manager.provider(id: "qoder") == nil)
        #expect(chat.barItems.isEmpty)
    }

    @Test("工具栏按钮按会话优先、全局兜底的当前供应商决定是否显示 Qoder 入口")
    func toolbarStateTracksConversationThenGlobalProvider() {
        var conversationPID: String? = nil
        var globalPID: String? = "qoder"
        var patSaved = false
        let state = QoderToolbarState(
            resolveProviderID: {
                QoderToolbarVisibility.effectiveProviderID(
                    conversationProviderID: conversationPID,
                    globalProviderID: globalPID
                )
            },
            checkHasPAT: { patSaved }
        )
        state.refresh()
        #expect(state.isQoderSelected)
        #expect(!state.hasPAT)

        conversationPID = "deepseek"
        state.refresh()
        #expect(!state.isQoderSelected)

        conversationPID = "qoder"
        state.refresh()
        #expect(state.isQoderSelected)

        conversationPID = nil
        globalPID = "openai"
        state.refresh()
        #expect(!state.isQoderSelected)

        patSaved = true
        state.refresh()
        #expect(state.hasPAT)
    }

    @Test("PAT 写入读取删除在测试隔离钥匙串命名空间内生效")
    func patKeychainRoundtripIsIsolated() throws {
        let previous = VendorAPIKeyTools.keychainService
        VendorAPIKeyTools.keychainService = "com.coffic.lumi.test.qoder.\(UUID().uuidString)"
        defer {
            VendorAPIKeyTools.keychainService = previous
        }

        let provider = QoderProvider()
        let fakePAT = "unit-test-fake-pat-token"
        provider.setApiKey(fakePAT)
        #expect(provider.getApiKey() == fakePAT)
        #expect(provider.hasApiKey())
        #expect((try? provider.resolveAPIKey()) == fakePAT)
        #expect(VendorAPIKeyTools.keychainService != "com.coffic.lumi.apikey")

        provider.removeApiKey()
        #expect(!provider.hasApiKey())
        #expect(throws: (any Error).self) {
            try provider.resolveAPIKey()
        }
    }

    // MARK: - result 尾帧丢失兜底与诊断（回归：已执行 git pull 成功却误报 Error）

    @Test("尾帧 result 丢失但退出码为 0 且已有流式正文时必须兜底成功返回防误报重跑")
    func parserRecoversStreamedTextWhenResultFrameLostOnExitZero() throws {
        var parser = QoderStreamParser()
        let session = "8b785021-01b5-4d5b-a946-2bfea40e5bde"
        let lines = [
            "{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"\(session)\"}",
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"先看分支\"}},\"session_id\":\"\(session)\"}",
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"拉取完成 ✅\"}},\"session_id\":\"\(session)\"}",
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"，已是最新 dev\"}},\"session_id\":\"\(session)\"}",
            "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"拉取完成 ✅，已是最新 dev\"}]},\"session_id\":\"\(session)\"}",
            "{\"type\":\"stream_event\",\"event\":{\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\"},\"usage\":{\"credits\":0.12}},\"session_id\":\"\(session)\"}",
        ]
        for line in lines {
            _ = parser.ingest(line: line)
        }

        let response = try parser.finalResponse(model: "MiniMax-M4", exitStatus: 0, stderr: "", stdout: lines.joined(separator: "\n"))
        #expect(response.content == "拉取完成 ✅，已是最新 dev")
        #expect(response.reasoningContent == "先看分支")
        #expect(response.stopReason == "end_turn")
        #expect(response.responseID == session)
        #expect(response.toolCalls == nil)
    }

    @Test("无增量 delta 时 result 帧丢失可由全量 assistant 正文兜底恢复")
    func parserRecoversAssistantTextWhenResultFrameLostAndNoDeltas() throws {
        var parser = QoderStreamParser()
        _ = parser.ingest(line: "{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"只读查询结果\"}]},\"session_id\":\"s-asst\"}")
        let response = try parser.finalResponse(model: "Auto", exitStatus: 0, stderr: "")
        #expect(response.content == "只读查询结果")
        #expect(response.responseID == "s-asst")
    }

    @Test("部分正文不得掩盖认证失败与非零退出码且错误详情须带诊断")
    func parserDoesNotMaskAuthOrExitFailureWithPartialText() {
        var authParser = QoderStreamParser()
        _ = authParser.ingest(line: "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"半截输出\"}},\"session_id\":\"s1\"}")
        do {
            _ = try authParser.finalResponse(
                model: "Auto",
                exitStatus: 0,
                stderr: "Failed to authenticate: The QODERCN_PERSONAL_ACCESS_TOKEN token was rejected."
            )
            Issue.record("认证失败不得被部分正文掩盖为成功")
        } catch let error as QoderProviderError {
            guard case .authenticationFailed = error else {
                Issue.record("期望 authenticationFailed，实际 \(error)")
                return
            }
        } catch {
            Issue.record("错误类型不符：\(error)")
        }

        var exitParser = QoderStreamParser()
        _ = exitParser.ingest(line: "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"半截输出\"}},\"session_id\":\"s1\"}")
        do {
            _ = try exitParser.finalResponse(model: "Auto", exitStatus: 1, stderr: "", stdout: "fatal: some upstream detail\n")
            Issue.record("非零退出码不得被部分正文掩盖为成功")
        } catch let error as QoderProviderError {
            guard case .cliExited(let status, let detail) = error else {
                Issue.record("期望 cliExited，实际 \(error)")
                return
            }
            #expect(status == 1)
            #expect(detail.contains("fatal: some upstream detail"))
        } catch {
            Issue.record("错误类型不符：\(error)")
        }
    }

    #if os(macOS)
    @Test("慢速行消费不阻塞管道读取且全部行严格 FIFO 不丢失", .timeLimit(.minutes(1)))
    func cliRunnerDeliversAllLinesInOrderWithSlowConsumer() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QoderRunnerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let script = dir.appendingPathComponent("burst.sh")
        let scriptBody = "#!/bin/sh\ni=1\nwhile [ \"$i\" -le 4000 ]; do\n  echo \"line-$i\"\n  i=$((i+1))\ndone\n"
        try scriptBody.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let collector = LockedLinesCollector()
        let result = try await QoderCLIRunner.run(
            executablePath: script.path,
            arguments: [],
            environment: ["PATH": "/usr/bin:/bin"],
            workingDirectory: dir,
            timeoutSeconds: 30
        ) { line in
            collector.append(line)
            try? await Task.sleep(nanoseconds: 200_000)
        }

        #expect(result.exitStatus == 0)
        let lines = collector.lines
        #expect(lines.count == 4000, "onStdoutLine 应收满 4000 行，实际 \(lines.count)")
        #expect(lines.first == "line-1")
        #expect(lines.last == "line-4000")
        #expect(lines == (1...4000).map { "line-\($0)" }, "消费侧必须严格保持 FIFO 顺序")
        #expect(result.stdout.split(separator: "\n").count == 4000, "stdout 缓冲不应因慢消费丢行")
    }

    @Test("端到端模拟 result 尾帧丢失：首轮不误报失败且次轮 resume 不重发旧命令", .timeLimit(.minutes(1)))
    func providerStreamCompleteRecoversMissingResultAndResumesNextTurn() async throws {
        let previousService = VendorAPIKeyTools.keychainService
        VendorAPIKeyTools.keychainService = "com.coffic.lumi.test.qoder.recover.\(UUID().uuidString)"
        defer { VendorAPIKeyTools.keychainService = previousService }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QoderE2ERecover-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let script = dir.appendingPathComponent("qoderclicn")
        let scriptBody = """
        #!/bin/sh
        for arg in "$@"; do printf '%s\\n' "$arg"; done >> "$ARGV_LOG_FILE"
        printf '%s\\n' '---ARGV-END---' >> "$ARGV_LOG_FILE"
        cat <<'QODER_EOF'
        {"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"拉取完成 "}},"session_id":"sess-e2e-1"}
        {"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"✅"}},"session_id":"sess-e2e-1"}
        {"type":"assistant","message":{"content":[{"type":"text","text":"拉取完成 ✅"}]},"session_id":"sess-e2e-1"}
        {"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"credits":0.01}},"session_id":"sess-e2e-1"}
        QODER_EOF
        exit 0

        """
        try scriptBody.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let suite = "QoderRecoverTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settingsStore = QoderSettingsStore(defaults: defaults)
        settingsStore.customCLIPath = script.path

        let argvLog = dir.appendingPathComponent("argv.log")
        let provider = QoderProvider(
            settingsStore: settingsStore,
            environmentOverride: ["ARGV_LOG_FILE": argvLog.path, "PATH": "/usr/bin:/bin"]
        )
        provider.setApiKey("unit-test-fake-pat")
        defer { provider.removeApiKey() }

        let conversationID = UUID()
        let first = try await provider.streamComplete(
            LLMRequest(
                conversationID: conversationID,
                messages: [LLMMessage(role: .user, content: "pull")],
                model: "MiniMax-M4"
            )
        ) { _ in }
        #expect(first.content == "拉取完成 ✅")
        #expect(first.responseID == "sess-e2e-1")
        #expect(first.stopReason == "end_turn")

        let second = try await provider.streamComplete(
            LLMRequest(
                conversationID: conversationID,
                messages: [
                    LLMMessage(role: .user, content: "pull"),
                    LLMMessage(role: .assistant, content: "拉取完成 ✅"),
                    LLMMessage(role: .user, content: "再看看 status"),
                ],
                model: "MiniMax-M4"
            )
        ) { _ in }
        #expect(second.content == "拉取完成 ✅")

        let rawLog = try String(contentsOf: argvLog, encoding: .utf8)
        let invocations = rawLog
            .components(separatedBy: "---ARGV-END---\n")
            .map { $0.split(separator: "\n").map(String.init) }
            .filter { !$0.isEmpty }
        #expect(invocations.count == 2)
        let secondArgs = try #require(invocations.last)
        let resumeIdx = try #require(secondArgs.firstIndex(of: "--resume"))
        #expect(secondArgs[resumeIdx + 1] == "sess-e2e-1")
        let promptIdx = try #require(secondArgs.firstIndex(of: "-p"))
        #expect(secondArgs[promptIdx + 1] == "再看看 status")
    }
    #endif

    // MARK: - 执行托管模式与推理档位契约

    @Test("Qoder 声明外部 Agent 托管模式以让内核收敛原生专属功能")
    func providerDeclaresExternalAgentExecutionMode() {
        let provider = QoderProvider()
        #expect(provider.providerInfo.executionMode == .externalAgent)
        #expect(provider.providerInfo.models.allSatisfy { $0.supportsTools == false })
    }

    @Test("Qoder 模型声明 CLI 支持的全部推理档位且支持关闭思考")
    func modelInfoDeclaresSupportedReasoningEfforts() {
        let provider = QoderProvider()
        // qoderclicn --reasoning-effort 原生接受 low/medium/high/xhigh/max；
        // supportedEfforts 留空会让 ReasoningMenuOptions 只剩「关闭」一项。
        let expected = ["low", "medium", "high", "xhigh", "max"]
        for model in provider.providerInfo.models {
            #expect(model.reasoning?.supportedEfforts == expected)
            #expect(model.reasoning?.offStrategy == .disableThinkingParameter)
        }
    }
}

private final class LockedLinesCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ line: String) {
        lock.lock()
        storage.append(line)
        lock.unlock()
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

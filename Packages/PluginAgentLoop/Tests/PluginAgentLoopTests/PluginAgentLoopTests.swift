import Testing
import Foundation
import KitLLM
import KitAgentTool
@testable import PluginAgentLoop
import ProviderAgentLoop
import ProviderConversation
import ProviderLifecycleHooks
import ProviderMessage
import ProviderMessageStreaming
import ProviderLLMContext
import ProviderLLMManager
import ProviderToolManager

@MainActor
@Test func testPluginInitialization() async throws {
    let plugin = PluginAgentLoop()
    #expect(plugin.id == "com.coffic.lumi.plugin.agent-loop")
    #expect(plugin.order == 8)
}

@MainActor
@Test func testPluginMetadata() async throws {
    let plugin = PluginAgentLoop()
    let metadata = plugin.metadata
    #expect(metadata.name == "Plugin Agent Loop")
    #expect(metadata.category == .core)
}

@Test("willSendToLLM message restoration preserves assistant tool calls")
func testMessageFromLLMMessagePreservesToolCalls() {
    let conversationID = UUID()
    let message = LLMMessage(
        role: .assistant,
        content: "",
        toolCalls: [
            LLMToolCall(id: "tool-1", name: "run_command", arguments: "{\"command\":\"git status\"}")
        ],
        reasoningContent: "先检查状态"
    )

    let restored = messageFromLLMMessage(message, conversationID: conversationID)

    #expect(restored.conversationID == conversationID)
    #expect(restored.toolCalls == [
        MessageToolCall(id: "tool-1", name: "run_command", arguments: "{\"command\":\"git status\"}")
    ])
    #expect(restored.reasoningContent == "先检查状态")
}

@Test("provider-reused tool-call IDs are normalized across the conversation")
func testToolCallIdentityNormalizerAvoidsConversationCollisions() {
    let response = LLMResponse(
        content: "",
        model: "kimi-k3",
        toolCalls: [
            LLMToolCall(id: "ls_0", name: "ls", arguments: "{\"path\":\"/app\"}"),
            LLMToolCall(id: "ls_1", name: "ls", arguments: "{\"path\":\"/packages\"}")
        ],
        rawResponseJSON: "original-response",
        rawStreamEventsJSON: "original-events",
        stopReason: "tool_calls"
    )

    let normalized = ToolCallIdentityNormalizer.normalize(
        response,
        avoiding: ["ls_0"]
    )
    let toolCalls = normalized.toolCalls ?? []

    #expect(toolCalls.count == 2)
    #expect(toolCalls[0].id != "ls_0")
    #expect(toolCalls[0].id != toolCalls[1].id)
    #expect(toolCalls[1].id == "ls_1")
    #expect(toolCalls.map(\.arguments) == ["{\"path\":\"/app\"}", "{\"path\":\"/packages\"}"])
    #expect(normalized.rawResponseJSON == "original-response")
    #expect(normalized.rawStreamEventsJSON == "original-events")
    #expect(normalized.stopReason == "tool_calls")
}

@Test("duplicate tool-call IDs within one provider response are normalized")
func testToolCallIdentityNormalizerAvoidsResponseCollisions() {
    let normalized = ToolCallIdentityNormalizer.normalize(
        LLMResponse(
            content: "",
            toolCalls: [
                LLMToolCall(id: "same", name: "ls", arguments: "{}"),
                LLMToolCall(id: "same", name: "read_file", arguments: "{}")
            ]
        ),
        avoiding: []
    )

    let toolCalls = normalized.toolCalls ?? []
    #expect(toolCalls.map(\.id).count == Set(toolCalls.map(\.id)).count)
    #expect(toolCalls[0].id == "same")
    #expect(toolCalls[1].id != "same")
}

/// #287：归一化会重建 LLMResponse，重建时丢掉签名的话，带工具调用的
/// Anthropic 请求在下一轮就会因签名缺失被拒——而归一化恰好只在有工具
/// 调用时触发，正是签名必需的场景。
@Test("tool-call ID 归一化不丢 thinking 签名（#287）")
func testToolCallIdentityNormalizerPreservesThinkingSignature() {
    let normalized = ToolCallIdentityNormalizer.normalize(
        LLMResponse(
            content: "",
            toolCalls: [LLMToolCall(id: "ls_0", name: "ls", arguments: "{}")],
            reasoningContent: "先分析",
            thinkingSignature: "sig-abc123"
        ),
        avoiding: ["ls_0"]
    )

    #expect(normalized.reasoningContent == "先分析")
    #expect(normalized.thinkingSignature == "sig-abc123")
}

@Test("可恢复的 LLM 工具协议错误会重试当前回合")
func testRetryableLLMFailureRetriesCurrentTurn() {
    let turnID = UUID()
    let started = TurnReducer.reduce(
        TurnRuntime(),
        event: .startTurn(turnID: turnID)
    )
    #expect(started.1 == nil)

    let firstRetry = TurnReducer.reduce(
        started.0,
        event: .llmRetryableFailure(reason: "incomplete tool call")
    )
    #expect(firstRetry.1 == nil)
    #expect(firstRetry.0.phase == .requestingLLM(turnID: turnID))
    #expect(firstRetry.0.llmRecoveryAttempts == 1)
    #expect(firstRetry.0.llmRecoveryHint != nil)

    let secondRetry = TurnReducer.reduce(
        firstRetry.0,
        event: .llmRetryableFailure(reason: "incomplete tool call")
    )
    #expect(secondRetry.1 == nil)
    #expect(secondRetry.0.llmRecoveryAttempts == 2)

    let exhausted = TurnReducer.reduce(
        secondRetry.0,
        event: .llmRetryableFailure(reason: "incomplete tool call")
    )
    #expect(exhausted.1 == .failed("incomplete tool call"))
    #expect(exhausted.0.phase == .failed(reason: "incomplete tool call"))
}

@MainActor
@Test("重试入口只接受匹配的失败回合")
func testRetryTurnRequiresMatchingFailedTurn() async throws {
    let messages = DefaultMessageManager()
    let conversations = DefaultConversationManager()
    let llmManager = RoutingRecordingLLMManager()
    let conversationID = UUID()
    let failedTurnID = UUID()
    let loop = AgentLoopManager(
        messages: messages,
        llmManager: llmManager,
        toolManager: DefaultToolManagerProviding(),
        streaming: DefaultMessageStreamingProviding(),
        conversations: conversations,
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )
    loop.runtimes[conversationID] = TurnRuntime(
        phase: .failed(reason: "network down"),
        lastTurnID: failedTurnID,
        lastFailure: AgentLoopFailure(
            kind: .network,
            message: "network down",
            providerID: "conversation-provider",
            modelName: "conversation-model"
        )
    )

    do {
        _ = try await loop.retryTurn(in: conversationID, after: UUID())
        Issue.record("旧失败回合不应触发重试")
    } catch {
        #expect(error is AgentLoopError)
    }

    let outcome = try await loop.retryTurn(in: conversationID, after: failedTurnID)
    #expect(outcome == .completed)
    #expect(loop.lastFailure(for: conversationID) == nil)
}

@Test("LLM 失败结果保留原始错误供专用渲染器使用")
func testLLMFailureKeepsStructuredError() throws {
    let result = AgentLoopManager.LLMRequestResult.failure(
        error: VendorAPIError.missingAPIKey("OpenCode Go"),
        recoverable: false,
        reasoningContent: nil
    )

    guard case let .failure(error, recoverable, _) = result else {
        Issue.record("Expected an LLM failure result")
        return
    }

    let vendorError = try #require(error as? VendorAPIError)
    #expect(!recoverable)
    #expect(vendorError.renderKind == LLMErrorRenderKind.apiKeyMissing)
    #expect(vendorError.rawErrorDetail == "Missing API key for: OpenCode Go")
}

@Test("LLM 成功响应会清除工具协议恢复状态")
func testSuccessfulLLMResponseClearsRecoveryState() {
    let turnID = UUID()
    let started = TurnReducer.reduce(
        TurnRuntime(),
        event: .startTurn(turnID: turnID)
    )
    let retried = TurnReducer.reduce(
        started.0,
        event: .llmRetryableFailure(reason: "incomplete tool call")
    )

    let response = LLMResponse(content: "继续处理")
    let succeeded = TurnReducer.reduce(
        retried.0,
        event: .llmResponded(response: response, assistantMessageID: UUID())
    )
    #expect(succeeded.1 == .completed)
    #expect(succeeded.0.llmRecoveryAttempts == 0)
    #expect(succeeded.0.llmRecoveryHint == nil)
}

@Test("用户图片附件会转换为 LLM 图片")
func testMessageToLLMMessagePreservesUserImage() {
    let imageData = Data([0x89, 0x50, 0x4E, 0x47])
    let message = Message(
        conversationID: UUID(),
        role: .user,
        content: "这张图是什么",
        metadata: UserAttachmentMetadata.encodeImageAttachments([
            UserImageAttachment(
                mimeType: "image/png",
                base64Data: imageData.base64EncodedString(),
                fileName: "screen.png"
            )
        ])
    )

    let llmMessage = message.llmMessage

    #expect(llmMessage.images == [MessageImage(data: imageData, mimeType: "image/png")])
}

@Test("工具结果图片关联到 tool 消息而不是 assistant")
func testToolResultImageIsAttachedToToolMessage() {
    let conversationID = UUID()
    let imageData = Data([0x89, 0x50, 0x4E, 0x47])
    let assistant = Message(
        conversationID: conversationID,
        role: .assistant,
        content: "",
        toolCalls: [
            MessageToolCall(
                id: "read-image",
                name: "read_image",
                arguments: "{}",
                result: MessageToolResult(
                    content: "已读取图片",
                    imageAttachments: [MessageImageAttachment(data: imageData.base64EncodedString(), mimeType: "image/png")]
                )
            )
        ]
    )
    let tool = Message(
        conversationID: conversationID,
        role: .tool,
        content: "已读取图片",
        toolCallID: "read-image"
    )

    let messages = llmMessages(from: [assistant, tool])

    #expect(messages[0].role == .assistant)
    #expect(messages[0].images.isEmpty)
    #expect(messages[1].role == .tool)
    #expect(messages[1].images == [MessageImage(data: imageData, mimeType: "image/png")])
}

@Test("用户文本文件附件会转换为 LLM 用户正文")
func testMessageToLLMMessagePreservesUserFile() {
    let message = Message(
        conversationID: UUID(),
        role: .user,
        content: "第64行，else区块内加上 error 日志",
        metadata: UserAttachmentMetadata.encodeFileAttachments([
            UserFileAttachment(
                fileName: "ControlButtonsViewModel.swift",
                mimeType: "text/x-swift",
                textContent: "else { logger.error(\"failed\") }"
            ),
        ])
    )

    let llmMessage = message.llmMessage

    #expect(llmMessage.content.contains("ControlButtonsViewModel.swift"))
    #expect(llmMessage.content.contains("else { logger.error(\"failed\") }"))
}

@Test("LLM 图片恢复为消息时会保留附件 metadata")
func testMessageFromLLMMessagePreservesUserImage() {
    let conversationID = UUID()
    let imageData = Data([0xFF, 0xD8, 0xFF, 0xE0])
    let message = LLMMessage(
        role: .user,
        content: "请描述图片",
        images: [MessageImage(data: imageData, mimeType: "image/jpeg")]
    )

    let restored = messageFromLLMMessage(message, conversationID: conversationID)
    let attachments = UserAttachmentMetadata.decodeImageAttachments(from: restored.metadata)

    #expect(restored.conversationID == conversationID)
    #expect(attachments.count == 1)
    #expect(attachments[0].mimeType == "image/jpeg")
    #expect(Data(base64Encoded: attachments[0].base64Data) == imageData)
}

@MainActor
@Test("挂起 ask_user 时发送新消息会跳过挂起点并恢复原回合")
func testMessageObserverResumesSuspendedTurnWhenUserContinuesChatting() async throws {
    let messages = DefaultMessageManager()
    let loop = RecordingAgentLoop()
    let observer = MessageObserver(messages: messages, agentLoop: loop)
    defer { observer.cancel() }

    let conversationID = UUID()
    messages.insertMessage(
        Message(
            conversationID: conversationID,
            role: .assistant,
            content: "",
            toolCalls: [
                MessageToolCall(
                    id: "ask-1",
                    name: "ask_user",
                    arguments: "{\"question\":\"继续吗?\",\"mode\":\"yes_no\"}",
                    result: MessageToolResult(
                        content: "{\"question\":\"继续吗?\"}",
                        awaitingUserResponse: true
                    )
                )
            ]
        ),
        to: conversationID
    )
    messages.insertMessage(
        Message(conversationID: conversationID, role: .user, content: "继续聊"),
        to: conversationID
    )

    // MessageObserver 通过 Task 异步消费消息插入事件。
    try await Task.sleep(nanoseconds: 50_000_000)

    #expect(loop.runTurnCallCount == 0)
    let request = try #require(loop.resumeRequests.first)
    #expect(request.suspensionID == "userInput:ask-1")
    #expect(request.answer.contains("without answering"))
}

@MainActor
@Test("AgentLoop 始终把当前对话的供应商和模型传给请求")
func testAgentLoopUsesConversationProviderAndModel() async throws {
    let messages = DefaultMessageManager()
    let conversations = DefaultConversationManager()
    let llmManager = RoutingRecordingLLMManager()
    let conversationID = try conversations.createConversation(
        title: nil,
        projectPath: nil,
        providerID: "conversation-provider",
        modelName: "conversation-model"
    )
    let loop = AgentLoopManager(
        messages: messages,
        llmManager: llmManager,
        toolManager: DefaultToolManagerProviding(),
        streaming: DefaultMessageStreamingProviding(),
        conversations: conversations,
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )

    let outcome = try await loop.runTurn(in: conversationID)

    #expect(outcome == .completed)
    let request = try #require(llmManager.requests.first)
    #expect(request.providerID == "conversation-provider")
    #expect(request.modelID == LLMModelID(providerID: "conversation-provider", modelID: "conversation-model"))
    #expect(request.model == "conversation-model")
}

@MainActor
@Test("流式 LLM chunk 同时保留 reasoning 和普通内容")
func testAgentLoopStreamsReasoningAndContentFromSameChunk() async throws {
    let messages = DefaultMessageManager()
    let conversations = DefaultConversationManager()
    let streaming = DefaultMessageStreamingProviding()
    let llmManager = RoutingRecordingLLMManager()
    llmManager.streamedChunks = [
        LLMStreamChunk(reasoningContent: "think "),
        LLMStreamChunk(content: "hello", reasoningContent: "reason"),
    ]
    let conversationID = try conversations.createConversation(
        title: nil,
        projectPath: nil,
        providerID: "conversation-provider",
        modelName: "conversation-model"
    )
    var snapshots: [(stage: MessageStreamingStage, content: String?, reasoning: String?)] = []
    let observer = streaming.addMessageStreamingObserver { _ in
        let row = streaming.streamingMessage(for: conversationID)
        snapshots.append((streaming.stage(for: conversationID), row?.content, row?.reasoningContent))
    }
    defer { observer.cancel() }

    let loop = AgentLoopManager(
        messages: messages,
        llmManager: llmManager,
        toolManager: DefaultToolManagerProviding(),
        streaming: streaming,
        conversations: conversations,
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )

    let outcome = try await loop.runTurn(in: conversationID)

    #expect(outcome == .completed)
    #expect(snapshots.contains { $0.stage == .thinking && $0.reasoning == "think " })
    #expect(snapshots.contains {
        $0.stage == .generating && $0.content == "hello" && $0.reasoning == "think reason"
    })
}

@MainActor
@Test("挂起高风险工具审批时发送新消息不会绕过审批")
func testMessageObserverDoesNotSkipNonAskUserSuspension() async throws {
    let messages = DefaultMessageManager()
    let loop = RecordingAgentLoop(suspensionToolCallID: "approval-1")
    let observer = MessageObserver(messages: messages, agentLoop: loop)
    defer { observer.cancel() }

    let conversationID = UUID()
    messages.insertMessage(
        Message(
            conversationID: conversationID,
            role: .assistant,
            content: "",
            toolCalls: [
                MessageToolCall(
                    id: "approval-1",
                    name: "run_command",
                    arguments: "{}",
                    result: MessageToolResult(
                        content: "需要批准",
                        awaitingUserResponse: true
                    )
                )
            ]
        ),
        to: conversationID
    )
    messages.insertMessage(
        Message(conversationID: conversationID, role: .user, content: "继续聊"),
        to: conversationID
    )

    try await Task.sleep(nanoseconds: 50_000_000)

    #expect(loop.runTurnCallCount == 0)
    #expect(loop.resumeRequests.isEmpty)
}

@MainActor
@Test("应用重启后授权完成事件会从历史 assistant 消息恢复 Loop")
func testHistoricalAuthorizedCompletionRehydratesLoop() async {
    let messages = DefaultMessageManager()
    let conversationID = UUID()
    let turnID = UUID()
    let assistantMessageID = UUID()
    let toolCallID = "historical-call"
    messages.insertMessage(
        Message(
            id: assistantMessageID,
            conversationID: conversationID,
            role: .assistant,
            content: "",
            turnID: turnID,
            toolCalls: [
                MessageToolCall(
                    id: toolCallID,
                    name: "edit_file",
                    arguments: "{}",
                    authorizationState: ToolCallAuthorizationState.pendingAuthorization.rawValue
                ),
                MessageToolCall(
                    id: "remaining-call",
                    name: "read_file",
                    arguments: "{}"
                ),
            ]
        ),
        to: conversationID
    )

    let toolManager = DefaultToolManagerProviding()
    let loop = AgentLoopManager(
        messages: messages,
        llmManager: DefaultLLMManager(),
        toolManager: toolManager,
        streaming: DefaultMessageStreamingProviding(),
        conversations: DefaultConversationManager(),
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )

    await loop.handleToolManagerEvent(.authorizedCompleted(
        conversationID: conversationID,
        turnID: nil,
        toolCall: KitAgentTool.ToolCall(
            id: toolCallID,
            name: "edit_file",
            arguments: "{}",
            authorizationState: .userApproved
        ),
        result: ToolCallResult(content: "edited")
    ))

    let assistant = messages.message(id: assistantMessageID, in: conversationID)
    let updatedToolCall = assistant?.toolCalls?.first(where: { $0.id == toolCallID })
    #expect(updatedToolCall?.result?.content == "edited")
    #expect(updatedToolCall?.authorizationState == ToolCallAuthorizationState.userApproved.rawValue)
    #expect(loop.currentTurnID(for: conversationID) == turnID)
}

@MainActor
@Test("正常挂起回合收到授权完成事件后会继续剩余工具")
func testAuthorizedCompletionResumesSuspendedLoop() async {
    let messages = DefaultMessageManager()
    let conversationID = UUID()
    let turnID = UUID()
    let assistantMessageID = UUID()
    let toolCallID = "suspended-call"
    messages.insertMessage(
        Message(
            id: assistantMessageID,
            conversationID: conversationID,
            role: .assistant,
            content: "",
            turnID: turnID,
            toolCalls: [
                MessageToolCall(id: toolCallID, name: "edit_file", arguments: "{}"),
                MessageToolCall(id: "remaining-call", name: "read_file", arguments: "{}"),
            ]
        ),
        to: conversationID
    )

    let loop = AgentLoopManager(
        messages: messages,
        llmManager: DefaultLLMManager(),
        toolManager: DefaultToolManagerProviding(),
        streaming: DefaultMessageStreamingProviding(),
        conversations: DefaultConversationManager(),
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )
    loop.runtimes[conversationID] = TurnRuntime(
        phase: .awaitingUser(
            turnID: turnID,
            assistantMessageID: assistantMessageID,
            pendingToolCalls: [
                MessageToolCall(id: "remaining-call", name: "read_file", arguments: "{}"),
            ],
            suspension: AgentLoopSuspension(
                suspensionID: "userInput:\(toolCallID)",
                conversationID: conversationID,
                toolCallID: toolCallID,
                kind: "permission",
                payload: "需要批准"
            )
        )
    )

    await loop.handleToolManagerEvent(.authorizedCompleted(
        conversationID: conversationID,
        turnID: turnID,
        toolCall: KitAgentTool.ToolCall(
            id: toolCallID,
            name: "edit_file",
            arguments: "{}",
            authorizationState: .userApproved
        ),
        result: ToolCallResult(content: "edited")
    ))

    let updatedToolCall = messages.message(id: assistantMessageID, in: conversationID)?
        .toolCalls?.first(where: { $0.id == toolCallID })
    #expect(updatedToolCall?.result?.content == "edited")
    #expect(loop.currentTurnID(for: conversationID) == turnID)
}

@MainActor
private final class RoutingRecordingLLMManager: LLMManaging, LLMStreamingProviding, @unchecked Sendable {
    private let providersByID: [String: RoutingRecordingProvider] = [
        "global-provider": RoutingRecordingProvider(id: "global-provider", model: "global-model"),
        "conversation-provider": RoutingRecordingProvider(id: "conversation-provider", model: "conversation-model"),
    ]
    private(set) var requests: [LLMRequest] = []
    var streamedChunks: [LLMStreamChunk] = []

    var providerID: String { Self.managerProviderID }
    var providerInfo: LLMProviderInfo {
        LLMProviderInfo(id: providerID, displayName: "Test Manager", defaultModel: "", models: [], isLocal: true)
    }

    func complete(_ request: LLMRequest) async throws -> LLMResponse {
        requests.append(request)
        return LLMResponse(content: "ok", model: request.model)
    }

    func streamComplete(
        _ request: LLMRequest,
        onChunk: @escaping @Sendable (LLMStreamChunk) async -> Void
    ) async throws -> LLMResponse {
        requests.append(request)
        for chunk in streamedChunks {
            await onChunk(chunk)
        }
        return LLMResponse(content: "ok", model: request.model)
    }

    func allProviders() -> [any SuperLLMProvider] { Array(providersByID.values) }
    func provider(id: String) -> (any SuperLLMProvider)? { providersByID[id] }
    var providerCount: Int { providersByID.count }
    func register(_ provider: any SuperLLMProvider) throws {}
    func unregister(id: String) {}
    var selectedProviderID: String? { "global-provider" }
    var selectedModel: String? { "global-model" }
    func models(for providerID: String) -> [String] { providersByID[providerID]?.providerInfo.modelIDs ?? [] }
    func select(providerID: String, model: String?, reason: ModelSelectionReason) {}
}

@MainActor
private final class RoutingRecordingProvider: SuperLLMProvider {
    let providerInfo: LLMProviderInfo

    init(id: String, model: String) {
        providerInfo = LLMProviderInfo(
            id: id,
            displayName: id,
            defaultModel: model,
            models: [LLMModelInfo(id: model)],
            isLocal: true
        )
    }

    var providerID: String { providerInfo.id }

    func complete(_ request: LLMRequest) async throws -> LLMResponse {
        LLMResponse(content: "ok", model: request.model)
    }
}

@MainActor
private final class RecordingAgentLoop: AgentLoopProviding {
    private let pendingSuspension: AgentLoopSuspension

    private(set) var runTurnCallCount = 0
    private(set) var resumeRequests: [AgentTurnResumeRequest] = []

    init(suspensionToolCallID: String = "ask-1") {
        pendingSuspension = AgentLoopSuspension(
            suspensionID: "userInput:\(suspensionToolCallID)",
            conversationID: UUID(),
            toolCallID: suspensionToolCallID,
            kind: "userInput",
            payload: "{\"question\":\"继续吗?\"}"
        )
    }

    func addAgentLoopObserver(
        _ callback: @escaping (AgentLoopEvent) -> Void
    ) -> any AgentLoopObserverHandle {
        NoopAgentLoopObserverHandle()
    }

    func runTurn(in conversationID: UUID) async throws -> AgentLoopOutcome {
        runTurnCallCount += 1
        return .completed
    }

    func resumeTurn(
        in conversationID: UUID,
        request: AgentTurnResumeRequest
    ) async throws -> AgentLoopOutcome {
        resumeRequests.append(request)
        return .completed
    }

    func cancelTurn(in conversationID: UUID) {}

    func state(for conversationID: UUID) -> AgentLoopState { .suspended }

    func suspension(for conversationID: UUID) -> AgentLoopSuspension? {
        AgentLoopSuspension(
            suspensionID: pendingSuspension.suspensionID,
            conversationID: conversationID,
            toolCallID: pendingSuspension.toolCallID,
            kind: pendingSuspension.kind,
            payload: pendingSuspension.payload
        )
    }

    func isRunning(for conversationID: UUID) -> Bool { true }

    func currentTurnID(for conversationID: UUID) -> UUID? { nil }

    func setLifecycleHooks(_ hooks: (any LifecycleHooksProviding)?) {}
}

@MainActor
private final class NoopAgentLoopObserverHandle: AgentLoopObserverHandle {
    func cancel() {}
}

@MainActor
@Test("纯阶段 chunk 转发为流式阶段文案，正文到达后清除")
func testAgentLoopForwardsProviderPhaseChunks() async throws {
    let messages = DefaultMessageManager()
    let conversations = DefaultConversationManager()
    let streaming = DefaultMessageStreamingProviding()
    let llmManager = RoutingRecordingLLMManager()
    llmManager.streamedChunks = [
        LLMStreamChunk(eventTitle: "正在加载模型…"),
        LLMStreamChunk(content: "hello"),
    ]
    let conversationID = try conversations.createConversation(
        title: nil,
        projectPath: nil,
        providerID: "conversation-provider",
        modelName: "conversation-model"
    )
    var phases: [String?] = []
    let observer = streaming.addMessageStreamingObserver { _ in
        phases.append(streaming.phase(for: conversationID))
    }
    defer { observer.cancel() }

    let loop = AgentLoopManager(
        messages: messages,
        llmManager: llmManager,
        toolManager: DefaultToolManagerProviding(),
        streaming: streaming,
        conversations: conversations,
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )

    let outcome = try await loop.runTurn(in: conversationID)

    #expect(outcome == .completed)
    let phaseIndex = try #require(phases.firstIndex(of: "正在加载模型…"))
    // 正文到达后阶段必须清除，回合结束后同样为空。
    #expect(phases[phases.index(after: phaseIndex)...].allSatisfy { $0 == nil })
    #expect(streaming.phase(for: conversationID) == nil)
}

@MainActor
@Test("带正文或工具调用的 chunk 不上报阶段文案")
func testAgentLoopIgnoresPhaseOnOutputChunks() async throws {
    let messages = DefaultMessageManager()
    let conversations = DefaultConversationManager()
    let streaming = DefaultMessageStreamingProviding()
    let llmManager = RoutingRecordingLLMManager()
    llmManager.streamedChunks = [
        LLMStreamChunk(content: "hello", eventTitle: "生成中"),
    ]
    let conversationID = try conversations.createConversation(
        title: nil,
        projectPath: nil,
        providerID: "conversation-provider",
        modelName: "conversation-model"
    )
    var phases: [String?] = []
    let observer = streaming.addMessageStreamingObserver { _ in
        phases.append(streaming.phase(for: conversationID))
    }
    defer { observer.cancel() }

    let loop = AgentLoopManager(
        messages: messages,
        llmManager: llmManager,
        toolManager: DefaultToolManagerProviding(),
        streaming: streaming,
        conversations: conversations,
        contextProvider: PassthroughLLMContextProvider(messages: messages)
    )

    let outcome = try await loop.runTurn(in: conversationID)

    #expect(outcome == .completed)
    #expect(phases.allSatisfy { $0 == nil })
}

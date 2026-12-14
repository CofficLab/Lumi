import Foundation
import ProviderAgentLoop
import ProviderConversationState
import ProviderMessageStreaming
import Testing
@testable import PluginMessageListBrief

struct AgentActivityProjectionTests {
    private let conversationID = UUID()

    /// 测试内固定为恒等解析，断言的是词条 key 而不是宿主机语言。
    private static func identity(_ value: String) -> String { value }

    @Test("流式思考阶段映射为思考活动")
    func thinking() {
        let projection = AgentActivityProjection.resolve(
            conversationState: nil,
            streamingStage: .thinking,
            resolve: Self.identity
        )

        #expect(projection?.phase == .thinking)
        #expect(projection?.title == "Thinking…")
    }

    @Test("生成阶段映射为生成活动")
    func generating() {
        let projection = AgentActivityProjection.resolve(
            conversationState: nil,
            streamingStage: .generating,
            resolve: Self.identity
        )

        #expect(projection?.phase == .generating)
        #expect(projection?.title == "Generating reply…")
    }

    @Test("工具阶段展示具体工具描述")
    func executingTool() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            activity: .executingTool,
            jobActivity: ConversationJobActivity(
                currentJobCount: 1,
                runningJobCount: 1,
                recentJobDescription: "读取 Sources/App.swift"
            )
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            resolve: Self.identity
        )

        #expect(projection?.phase == .executingTool)
        #expect(projection?.title == "Executing")
        #expect(projection?.detail == "读取 Sources/App.swift")
    }

    @Test("多个工具任务显示任务数量")
    func multipleTools() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            activity: .executingTool,
            jobActivity: ConversationJobActivity(
                currentJobCount: 3,
                runningJobCount: 2,
                recentJobDescription: "搜索项目文件"
            )
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            resolve: Self.identity
        )

        #expect(projection?.title == "Executing 2 tasks")
        #expect(projection?.detail == "Latest: 搜索项目文件")
    }

    @Test("等待用户阶段不暴露工具输出")
    func waitingForUser() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            activity: .waitingForUser,
            jobActivity: ConversationJobActivity(
                currentJobCount: 1,
                runningJobCount: 1,
                recentJobDescription: "执行删除操作"
            )
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            resolve: Self.identity
        )

        #expect(projection?.phase == .waitingForUser)
        #expect(projection?.title == "Waiting for your confirmation")
        #expect(projection?.detail == "执行删除操作")
    }

    @Test("回合运行中但 activity 短暂为空时保留状态视图")
    func runningWithoutActivity() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            agentLoopState: .running
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            resolve: Self.identity
        )

        #expect(projection?.phase == .thinking)
        #expect(projection?.title == "Processing…")
    }

    @Test("回合暂停但 activity 短暂为空时保留等待状态")
    func suspendedWithoutActivity() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            agentLoopState: .suspended
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            resolve: Self.identity
        )

        #expect(projection?.phase == .waitingForUser)
        #expect(projection?.title == "Waiting for your confirmation")
    }

    @Test("空闲阶段不显示活动视图")
    func idle() {
        let projection = AgentActivityProjection.resolve(
            conversationState: nil,
            streamingStage: .idle
        )

        #expect(projection == nil)
    }

    // MARK: - §6 状态行恒为一行

    @Test("状态行在细节缺失时只显示标题")
    func statusLineWithoutDetail() {
        let projection = AgentActivityProjection(
            phase: .thinking,
            title: "正在思考…",
            detail: nil
        )

        #expect(projection.statusLineText == "正在思考…")
    }

    @Test("状态行在细节为空字符串时也不产生尾部分隔符")
    func statusLineWithEmptyDetail() {
        let projection = AgentActivityProjection(
            phase: .thinking,
            title: "正在思考…",
            detail: ""
        )

        #expect(projection.statusLineText == "正在思考…")
    }

    @Test("状态行把标题与细节合并到同一行")
    func statusLineMergesDetail() {
        let projection = AgentActivityProjection(
            phase: .executingTool,
            title: "正在执行",
            detail: "正在读取 Sources/App.swift"
        )

        #expect(projection.statusLineText == "正在执行 · 正在读取 Sources/App.swift")
    }

    @Test("状态行恒为单行文本，不含换行")
    func statusLineIsSingleLine() {
        let projection = AgentActivityProjection(
            phase: .executingTool,
            title: "正在执行",
            detail: "正在读取 Sources/App.swift"
        )

        #expect(!projection.statusLineText.contains("\n"))
    }

    @Test("每个活动阶段都能产出一行状态文本")
    func everyStageProducesSingleLineStatusText() {
        let stages: [MessageStreamingStage] = [.sending, .thinking, .generating]

        for stage in stages {
            guard let projection = AgentActivityProjection.resolve(
                conversationState: nil,
                streamingStage: stage
            ) else {
                Issue.record("\(stage) 阶段应产出活动投影")
                continue
            }
            #expect(!projection.statusLineText.isEmpty, "\(stage) 阶段应产出非空状态文本")
            #expect(!projection.statusLineText.contains("\n"), "\(stage) 阶段的状态文本不应换行")
        }
    }

    // MARK: - 供应商阶段与已等待时长

    @Test("供应商阶段文案接管等待阶段标题")
    func providerPhaseOverridesWaitingTitle() {
        let projection = AgentActivityProjection.resolve(
            conversationState: nil,
            streamingStage: .thinking,
            providerPhase: "正在加载模型…",
            resolve: Self.identity
        )

        #expect(projection?.title == "正在加载模型…")
        #expect(projection?.detail == nil)
    }

    @Test("工具执行阶段不被供应商阶段覆盖")
    func providerPhaseDoesNotOverrideToolPhase() {
        let state = ConversationStateSnapshot(
            conversationID: conversationID,
            activity: .executingTool,
            jobActivity: ConversationJobActivity(
                currentJobCount: 1,
                runningJobCount: 1,
                recentJobDescription: "读取 Sources/App.swift"
            )
        )

        let projection = AgentActivityProjection.resolve(
            conversationState: state,
            streamingStage: .idle,
            providerPhase: "正在加载模型…",
            resolve: Self.identity
        )

        #expect(projection?.title == "Executing")
        #expect(projection?.detail == "读取 Sources/App.swift")
    }

    @Test("空供应商阶段不接管标题")
    func emptyProviderPhaseKeepsGenericTitle() {
        let projection = AgentActivityProjection.resolve(
            conversationState: nil,
            streamingStage: .thinking,
            providerPhase: "",
            resolve: Self.identity
        )

        #expect(projection?.title == "Thinking…")
    }

    @Test("等待起点存在时状态行追加已等待时长")
    func statusLineAppendsElapsedWait() {
        let started = Date(timeIntervalSince1970: 1_000)
        let projection = AgentActivityProjection(
            phase: .thinking,
            title: "正在思考…",
            detail: nil,
            waitStartedAt: started
        )

        let line = projection.statusLineText(now: started.addingTimeInterval(5))
        #expect(line.hasPrefix("正在思考… · "))
        #expect(line.contains("5"))
        #expect(projection.statusLineText == "正在思考…")
    }

    @Test("不足一秒不追加已等待时长")
    func statusLineOmitsSubSecondWait() {
        let started = Date(timeIntervalSince1970: 1_000)
        let projection = AgentActivityProjection(
            phase: .thinking,
            title: "正在思考…",
            detail: nil,
            waitStartedAt: started
        )

        #expect(projection.statusLineText(now: started.addingTimeInterval(0.5)) == "正在思考…")
    }

    @Test("无等待起点时不追加已等待时长")
    func statusLineWithoutWaitStartOmitsElapsed() {
        let projection = AgentActivityProjection(
            phase: .thinking,
            title: "正在思考…",
            detail: nil
        )

        #expect(projection.statusLineText(now: Date(timeIntervalSince1970: 2_000)) == "正在思考…")
    }
}

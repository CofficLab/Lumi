import Foundation
import ProviderMessage
import Testing
@testable import PluginSubagent

/// #1328 Task 1：子代理名字策略、树内分配与载荷持久化。
///
/// 名字是树内寻址的唯一标识：3-32 位，小写字母开头，其余为小写字母、
/// 数字或连字符；根会话固定叫 `lead`，子代理不得占用。默认名从
/// `agent-1` 起跳过已占用的序号；同名在内存占用与已持久化载荷上都必须被拒绝。
@MainActor
@Suite("Subagent Identity")
struct SubagentIdentityTests {

    // MARK: - 名字校验

    @Test("合法名字：小写字母开头、字母/数字/连字符、3-32 位")
    func validNames() {
        for name in ["agent-1", "explorer", "a-b", "abc", "x1y", String(repeating: "a", count: 32)] {
            #expect(SubagentNamePolicy.isValid(name), "\(name) 应当合法")
        }
    }

    @Test("非法名字：长度、大小写、字符集与根保留名")
    func invalidNames() {
        for name in [
            "ab", "a", "", "   ",
            String(repeating: "a", count: 33),
            "Agent", "agent_1", "1agent", "-agent", "agent.1", "lead", " lead ",
        ] {
            #expect(!SubagentNamePolicy.isValid(name), "\(name) 应当非法")
        }
    }

    @Test("默认名从 agent-1 起，跳过已占用的序号")
    func defaultNaming() {
        #expect(SubagentNamePolicy.defaultName(avoiding: []) == "agent-1")
        #expect(SubagentNamePolicy.defaultName(avoiding: ["agent-1"]) == "agent-2")
        #expect(SubagentNamePolicy.defaultName(avoiding: ["agent-2"]) == "agent-1")
        #expect(
            SubagentNamePolicy.defaultName(avoiding: ["agent-1", "agent-2", "agent-4"]) == "agent-3"
        )
    }

    // MARK: - 树内分配

    @Test("同一父会话的连续默认分配互不相同")
    func concurrentDefaultsGetDistinctNames() throws {
        let allocator = SubagentNameAllocator()
        let parent = UUID()
        let first = try allocator.allocate(
            requested: nil, parentConversationID: parent, persistedNames: []
        )
        let second = try allocator.allocate(
            requested: nil, parentConversationID: parent, persistedNames: []
        )
        #expect(first == "agent-1")
        #expect(second == "agent-2")
    }

    @Test("不同父会话的名字空间互不影响")
    func nameSpacesArePerParent() throws {
        let allocator = SubagentNameAllocator()
        let firstParent = UUID()
        let secondParent = UUID()
        _ = try allocator.allocate(
            requested: "explorer", parentConversationID: firstParent, persistedNames: []
        )
        let other = try allocator.allocate(
            requested: "explorer", parentConversationID: secondParent, persistedNames: []
        )
        #expect(other == "explorer")
    }

    @Test("显式重名（内存占用或已持久化载荷）被拒绝")
    func duplicatesRejected() throws {
        let allocator = SubagentNameAllocator()
        let parent = UUID()
        _ = try allocator.allocate(
            requested: "explorer", parentConversationID: parent, persistedNames: []
        )
        #expect(throws: SubagentNameError.duplicate("explorer")) {
            _ = try allocator.allocate(
                requested: "explorer", parentConversationID: parent, persistedNames: []
            )
        }
        #expect(throws: SubagentNameError.duplicate("researcher")) {
            _ = try allocator.allocate(
                requested: "researcher",
                parentConversationID: UUID(),
                persistedNames: ["researcher"]
            )
        }
    }

    @Test("非法显式名字被拒绝")
    func invalidRequestedRejected() {
        let allocator = SubagentNameAllocator()
        #expect(throws: SubagentNameError.invalid("Agent")) {
            _ = try allocator.allocate(
                requested: "Agent", parentConversationID: UUID(), persistedNames: []
            )
        }
    }

    @Test("显式名字去首尾空白后再校验与占用")
    func requestedNameIsTrimmed() throws {
        let allocator = SubagentNameAllocator()
        let name = try allocator.allocate(
            requested: "  explorer  ", parentConversationID: UUID(), persistedNames: []
        )
        #expect(name == "explorer")
    }

    @Test("释放占用后可重新分配同名")
    func releaseFreesName() throws {
        let allocator = SubagentNameAllocator()
        let parent = UUID()
        _ = try allocator.allocate(
            requested: "explorer", parentConversationID: parent, persistedNames: []
        )
        allocator.release("explorer", parentConversationID: parent)
        let again = try allocator.allocate(
            requested: "explorer", parentConversationID: parent, persistedNames: []
        )
        #expect(again == "explorer")
    }

    // MARK: - 载荷持久化

    @Test("名字随卡片载荷编码与解码往返")
    func payloadCarriesName() throws {
        let payload = SubagentTimeline.Payload(
            label: "Research",
            parentConversationID: UUID(),
            childConversationID: UUID(),
            jobID: "job-name",
            name: "explorer"
        )
        let decoded = try #require(
            SubagentTimeline.decodePayload(from: SubagentTimeline.metadata(for: payload))
        )
        #expect(decoded == payload)
        #expect(decoded.name == "explorer")
    }

    @Test("旧卡片载荷（无 name 字段）重启解码为 nil")
    func legacyPayloadDecodesWithoutName() throws {
        let legacy = """
        {"label":"Old","parentConversationID":"\(UUID().uuidString)",\
        "childConversationID":"\(UUID().uuidString)","jobID":"job-legacy"}
        """
        let payload = try #require(
            SubagentTimeline.decodePayload(from: [SubagentTimeline.payloadKey: legacy])
        )
        #expect(payload.label == "Old")
        #expect(payload.name == nil)
    }

    @Test("从父会话消息收集已落箱子代理名字，忽略非卡片消息与无名字旧载荷")
    func childNamesScansCards() {
        let parentID = UUID()
        let named = SubagentTimeline.message(
            conversationID: parentID,
            turnID: nil,
            payload: .init(
                label: "A",
                parentConversationID: parentID,
                childConversationID: UUID(),
                jobID: "job-a",
                name: "explorer"
            )
        )
        let alsoNamed = SubagentTimeline.message(
            conversationID: parentID,
            turnID: nil,
            payload: .init(
                label: "B",
                parentConversationID: parentID,
                childConversationID: UUID(),
                jobID: "job-b",
                name: "researcher"
            )
        )
        let legacyCard = SubagentTimeline.message(
            conversationID: parentID,
            turnID: nil,
            payload: .init(
                label: "C",
                parentConversationID: parentID,
                childConversationID: UUID(),
                jobID: "job-c"
            )
        )
        let plain = Message(conversationID: parentID, role: .user, content: "hello")

        let names = SubagentTimeline.childNames(in: [named, alsoNamed, legacyCard, plain])
        #expect(names == ["explorer", "researcher"])
    }
}

import Foundation
import ProviderMessage

/// 后台抽取的输入构造与回合实质性判定（#1321）。
enum MemoryExtractionPrompt {
    /// 单次抽取输入的上限；超长回合只取尾部，保证成本可控。
    static let maximumInputCharacters = 8_000
    /// 低于该字符数的回合视为「无实质内容」，不触发抽取。
    static let minimumTurnCharacters = 40

    static let systemPrompt = """
    You extract durable memories from a finished conversation turn.

    Save only information that will still matter in future conversations:
    - user preferences, habits and stable facts
    - corrections or feedback about how the assistant should work
    - project conventions, decisions and constraints
    - reusable references (documents, endpoints, identifiers)

    Do NOT save: transient task state, greetings, restating the conversation,
    or anything already present in the existing memory list below.

    Reply with a JSON array only, no prose. Each item:
    {"type":"user|feedback|project|reference","name":"short unique title",
     "description":"one sentence","content":"the durable detail",
     "scope":"global|project"}

    Use scope "global" for user/feedback; "project" for project/reference
    when the discussion is tied to the current project. Reply with [] when
    nothing is worth saving. At most 5 items.
    """

    /// 把本回合的用户与助手内容拼成抽取输入。
    static func input(userText: String, assistantText: String) -> String {
        var text = "User:\n\(userText)\n\nAssistant:\n\(assistantText)"
        if text.count > maximumInputCharacters {
            text = String(text.suffix(maximumInputCharacters))
        }
        return text
    }

    /// 回合是否值得抽取：必须有一条非空用户消息和一条非空助手消息，
    /// 且总长度达到下限。时间线事件与工具结果不参与。
    static func isSubstantive(_ messages: [Message]) -> Bool {
        let userText = combined(messages, role: .user)
        let assistantText = combined(messages, role: .assistant)
        guard !userText.isEmpty, !assistantText.isEmpty else { return false }
        return userText.count + assistantText.count >= minimumTurnCharacters
    }

    static func turnTexts(_ messages: [Message]) -> (user: String, assistant: String) {
        (combined(messages, role: .user), combined(messages, role: .assistant))
    }

    private static func combined(_ messages: [Message], role: MessageRole) -> String {
        messages
            .filter { $0.role == role && !$0.isError && $0.renderKind == nil }
            .map { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}

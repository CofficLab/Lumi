import Foundation

struct QoderHistoryTurn: Equatable, Sendable {
    let isUser: Bool
    let text: String
}

struct QoderSessionState: Equatable, Sendable {
    var sessionID: String
    var syncedUserTurns: [String]
    var systemPrompt: String?
    var contextKey: String = ""
}

struct QoderTurnPlan: Equatable, Sendable {
    let sessionID: String
    let resume: Bool
    let noPersistence: Bool
    let prompt: String
    let syncedUserTurns: [String]
    let contextKey: String
}

enum QoderSessionCoordinator {
    /// 会话复用规则：仅当 contextKey（工具档位 + 工作目录）、systemPrompt 未变、
    /// 已同步用户消息仍是当前历史前缀、且有新增用户消息时走 `--resume`；
    /// 其余情况（首次对话、档位/cwd 切换、历史压缩/编辑、重生成同一问题）新建 `--session-id`
    /// 并持久化会话平铺重灌上下文，保证提交进 sessionStore 的 session 下一轮可真实 resume。
    static func makePlan(
        systemPrompt: String?,
        history: [QoderHistoryTurn],
        existing: QoderSessionState?,
        contextKey: String = "",
        newSessionID: String = UUID().uuidString.lowercased()
    ) -> QoderTurnPlan? {
        let userTurns = history.filter(\.isUser).map(\.text)
        guard !userTurns.isEmpty else { return nil }

        if let existing,
           existing.systemPrompt == systemPrompt,
           existing.contextKey == contextKey,
           userTurns.count > existing.syncedUserTurns.count,
           Array(userTurns.prefix(existing.syncedUserTurns.count)) == existing.syncedUserTurns {
            let unsent = userTurns[existing.syncedUserTurns.count...]
            return QoderTurnPlan(
                sessionID: existing.sessionID,
                resume: !existing.syncedUserTurns.isEmpty,
                noPersistence: false,
                prompt: unsent.joined(separator: "\n\n"),
                syncedUserTurns: userTurns,
                contextKey: contextKey
            )
        }

        return QoderTurnPlan(
            sessionID: newSessionID,
            resume: false,
            noPersistence: false,
            prompt: flattenHistoryPrompt(history) ?? userTurns.last ?? "",
            syncedUserTurns: userTurns,
            contextKey: contextKey
        )
    }

    /// 截取到最后一条 user 消息为止（丢弃重生成场景下的旧 assistant 尾部），平铺为纯文本上下文。
    static func flattenHistoryPrompt(_ history: [QoderHistoryTurn]) -> String? {
        guard let lastUserIndex = history.lastIndex(where: \.isUser) else { return nil }
        let sliced = history[...lastUserIndex]
        if sliced.count == 1 {
            return sliced[sliced.startIndex].text
        }
        let body = sliced
            .map { ($0.isUser ? "用户：" : "助手：") + $0.text }
            .joined(separator: "\n\n")
        return "以下是此前的对话记录，请接着回答最后一条用户消息：\n\n\(body)"
    }

    static func buildArguments(
        plan: QoderTurnPlan,
        model: String,
        systemPrompt: String?,
        reasoningOff: Bool,
        reasoningEffort: String?,
        toolMode: QoderToolMode = .chatOnly
    ) -> [String] {
        var args: [String] = [
            "-p", plan.prompt,
            "-m", model,
            "-o", "stream-json",
            "--include-partial-messages",
            "--setting-sources", "",
            "--mcp-config", "{\"mcpServers\":{}}",
            "--strict-mcp-config",
            "--permission-mode", toolMode.permissionMode,
        ]
        if let allowed = toolMode.allowedToolsArgument, !allowed.isEmpty {
            args += ["--allowed-tools", allowed]
        }
        if let systemPrompt, !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args += ["--system-prompt", systemPrompt]
        }
        if reasoningOff {
            args += ["--thinking", "disabled"]
        } else if let reasoningEffort, !reasoningEffort.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            args += ["--reasoning-effort", reasoningEffort]
        }
        if plan.resume {
            args += ["--resume", plan.sessionID]
        } else {
            args += ["--session-id", plan.sessionID]
        }
        if plan.noPersistence {
            args.append("--no-session-persistence")
        }
        // --tools 是可变参数（<tools...>），必须放在参数表末尾，避免吞掉后面的 flag 或 prompt。
        args += ["--tools", toolMode.toolsArgument]
        return args
    }
}

actor QoderSessionStore {
    private var states: [UUID: QoderSessionState] = [:]

    func state(for conversationID: UUID) -> QoderSessionState? {
        states[conversationID]
    }

    func commit(conversationID: UUID, state: QoderSessionState) {
        states[conversationID] = state
    }

    func invalidate(conversationID: UUID) {
        states.removeValue(forKey: conversationID)
    }
}

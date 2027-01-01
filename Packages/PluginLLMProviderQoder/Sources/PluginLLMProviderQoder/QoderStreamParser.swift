import Foundation
import KitLLM

/// 解析 `qoderclicn -o stream-json --include-partial-messages` 输出的 NDJSON 流。
///
/// 实测协议要点：
/// - 增量在 `stream_event.event`（Anthropic 风格事件）里：`text_delta.delta.text`、`thinking_delta.delta.thinking`；
/// - 随后还会推送一份全量 `assistant` 消息，若同时累加会让正文翻倍，因此只把它作为「一个 delta 都没收到」时的兜底；
/// - `result` 事件带 `is_error`、`subtype`、`result`（最终正文）、`session_id`、`stop_reason`、`total_credits`；
///   `usage` 中 token 数恒为 0，计费走 credits，因此 token 计数字段一律返回 nil，不伪造 0。
struct QoderStreamParser {
    private(set) var sessionID: String?
    private(set) var totalCredits: Double?
    private(set) var didReceiveResult = false
    private(set) var resultIsError = false
    private(set) var resultSubtype: String?
    private(set) var resultText: String?

    private var textContent = ""
    private var reasoningContent = ""
    private var fallbackAssistantText = ""
    private var stopReason: String?
    private var rawResultLine: String?
    private var reportedToolIDs = Set<String>()

    mutating func ingest(line: String) -> [LLMStreamChunk] {
        guard line.hasPrefix("{"), let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return []
        }

        if let sid = obj["session_id"] as? String, !sid.isEmpty {
            sessionID = sid
        }

        switch type {
        case "stream_event":
            guard let event = obj["event"] as? [String: Any],
                  let eventType = event["type"] as? String else { return [] }
            if eventType == "message_delta", let stop = event["delta"] as? [String: Any] {
                if let s = stop["stop_reason"] as? String { stopReason = s }
                if let credits = (event["usage"] as? [String: Any])?["credits"] as? Double {
                    totalCredits = credits
                }
            }
            guard eventType == "content_block_delta",
                  let delta = event["delta"] as? [String: Any],
                  let deltaType = delta["type"] as? String else { return [] }
            if deltaType == "text_delta", let text = delta["text"] as? String, !text.isEmpty {
                textContent += text
                return [LLMStreamChunk(content: text)]
            }
            if deltaType == "thinking_delta", let thinking = delta["thinking"] as? String, !thinking.isEmpty {
                reasoningContent += thinking
                return [LLMStreamChunk(reasoningContent: thinking)]
            }
            return []

        case "assistant":
            guard let message = obj["message"] as? [String: Any],
                  let blocks = message["content"] as? [[String: Any]] else { return [] }
            if textContent.isEmpty {
                let texts = blocks.compactMap { block -> String? in
                    guard block["type"] as? String == "text" else { return nil }
                    return block["text"] as? String
                }
                if !texts.isEmpty {
                    fallbackAssistantText += texts.joined()
                }
            }
            // 工具进度走 reasoningContent chunk 实时预览（eventTitle 在 Lumi 流式链路无人消费），
            // 不写入持久化 textContent/reasoningContent 累加器，也不填 LLMStreamChunk.toolCalls，
            // 避免触发 Lumi 外层 AgentLoop 重复执行同名工具。
            var progressChunks: [LLMStreamChunk] = []
            for block in blocks where block["type"] as? String == "tool_use" {
                let toolID = (block["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
                guard reportedToolIDs.insert(toolID).inserted else { continue }
                let name = block["name"] as? String ?? "Tool"
                let summary = Self.toolSummary(name: name, input: block["input"] as? [String: Any])
                progressChunks.append(LLMStreamChunk(reasoningContent: "\n\n[工具] \(summary)\n"))
            }
            return progressChunks

        case "result":
            didReceiveResult = true
            resultIsError = (obj["is_error"] as? Bool) ?? false
            resultSubtype = obj["subtype"] as? String
            if let result = obj["result"] as? String {
                resultText = result
            }
            if let stop = obj["stop_reason"] as? String {
                stopReason = stop
            }
            if let credits = obj["total_credits"] as? Double {
                totalCredits = credits
            }
            rawResultLine = line
            return []

        default:
            return []
        }
    }

    func finalResponse(
        model: String?,
        exitStatus: Int32,
        stderr: String,
        stdout: String = ""
    ) throws -> LLMResponse {
        if resultIsError || (didReceiveResult && resultSubtype != nil && resultSubtype != "success") {
            let detail: String
            if let resultText, !resultText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                detail = Self.cleanErrorSummary(resultText)
            } else {
                detail = Self.failureDetail(stderr: stderr, stdout: stdout)
            }
            throw QoderProviderError.upstreamFailure(detail)
        }
        guard exitStatus == 0 else {
            if Self.looksLikeAuthFailure(stderr) {
                throw QoderProviderError.authenticationFailed
            }
            throw QoderProviderError.cliExited(
                status: exitStatus,
                detail: Self.failureDetail(stderr: stderr, stdout: stdout)
            )
        }
        if !didReceiveResult {
            if Self.looksLikeAuthFailure(stderr) {
                throw QoderProviderError.authenticationFailed
            }
            // CLI 在 process.exit(0) 前不等 stdout 异步写 flush，长会话下最后的 result 帧可能被丢弃；
            // 若正文 delta（或全量 assistant 兜底）已完整送达，直接复用已流式输出的正文判为成功，
            // 避免把已执行完的工具操作误报失败并诱导用户重跑，同时保留 sessionID 供下一轮 resume。
            let recovered = !textContent.isEmpty
                ? textContent
                : (fallbackAssistantText.isEmpty ? nil : fallbackAssistantText)
            if let recovered {
                return makeResponse(content: recovered, model: model)
            }
            throw QoderProviderError.missingResult(
                detail: Self.missingResultDetail(stderr: stderr, stdout: stdout)
            )
        }

        let content: String = !textContent.isEmpty
            ? textContent
            : (resultText.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackAssistantText)
        return makeResponse(content: content, model: model)
    }

    private func makeResponse(content: String, model: String?) -> LLMResponse {
        LLMResponse(
            content: content,
            model: model,
            toolCalls: nil,
            reasoningContent: reasoningContent.isEmpty ? nil : reasoningContent,
            inputTokenCount: nil,
            outputTokenCount: nil,
            cachedInputTokenCount: nil,
            cacheWriteInputTokenCount: nil,
            cacheTotalInputTokenCount: nil,
            responseID: sessionID,
            rawResponseJSON: rawResultLine,
            stopReason: stopReason ?? "end_turn",
            images: nil
        )
    }

    private static func failureDetail(stderr: String, stdout: String) -> String {
        let hasStderr = !stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let tail = summarizeStdoutTail(stdout)
        var parts: [String] = []
        if hasStderr {
            parts.append(cleanErrorSummary(stderr))
        }
        if !tail.isEmpty {
            parts.append("stdout 尾部：\(tail)")
        }
        let joined = parts.isEmpty ? "stderr 与 stdout 均无错误输出" : parts.joined(separator: "；")
        return String(joined.prefix(800))
    }

    private static func missingResultDetail(stderr: String, stdout: String) -> String {
        let hasStderr = !stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let tail = summarizeStdoutTail(stdout)
        var parts: [String] = []
        if hasStderr {
            parts.append(cleanErrorSummary(stderr))
        }
        if !tail.isEmpty {
            parts.append("stdout 尾部：\(tail)")
        }
        guard !parts.isEmpty else {
            return "进程退出码为 0，但 stdout 与 stderr 均未产生任何输出。"
        }
        return String(parts.joined(separator: "；").prefix(800))
    }

    private static func summarizeStdoutTail(
        _ stdout: String,
        maxLines: Int = 3,
        lineLimit: Int = 160
    ) -> String {
        let lines = stdout
            .split(whereSeparator: \.isNewline)
            .map { $0.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .suffix(max(1, min(20, maxLines)))
        let rendered = lines.map { line -> String in
            line.count > lineLimit ? String(line.prefix(lineLimit)) + "…" : line
        }
        return rendered.joined(separator: " | ")
    }

    static func looksLikeAuthFailure(_ text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "failed to authenticate",
            "token that was rejected",
            "qodercn_personal_access_token",
            "unauthorized",
            "401",
            "invalid token",
            "token expired",
        ]
        return markers.contains { lower.contains($0) }
    }

    static func toolSummary(name: String, input: [String: Any]?) -> String {
        guard let input else { return name }
        func compact(_ value: Any?, limit: Int = 120) -> String? {
            guard let raw = value as? String else { return nil }
            let singleLine = raw
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            guard !singleLine.isEmpty else { return nil }
            return singleLine.count > limit ? String(singleLine.prefix(limit)) + "…" : singleLine
        }
        switch name {
        case "Bash":
            return compact(input["command"]).map { "Bash: \($0)" } ?? name
        case "Read", "Edit", "Write", "NotebookEdit":
            return compact(input["file_path"] ?? input["notebook_path"]).map { "\(name): \($0)" } ?? name
        case "Grep", "Glob":
            return compact(input["pattern"]).map { "\(name): \($0)" } ?? name
        default:
            return name
        }
    }

    private static func cleanErrorSummary(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r", with: " ")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if singleLine.isEmpty { return "未知错误（无错误输出）" }
        return String(singleLine.prefix(400))
    }
}

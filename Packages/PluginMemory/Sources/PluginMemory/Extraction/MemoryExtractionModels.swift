import Foundation

/// 后台抽取产出的候选记忆（#1321）。
struct MemoryCandidate: Equatable, Sendable {
    let type: MemoryType
    let name: String
    let description: String
    let content: String
    /// 模型显式给出的作用域；`nil` 时按类型推断。
    let scope: MemoryScope?
}

/// 解析抽取模型的 JSON 输出。
///
/// 模型可能返回裸 JSON、带 ```json 围栏的 JSON，或包一层
/// `{"memories": [...]}`。字段缺失、类型非法或正文为空的候选项直接丢弃，
/// 同一批内按名称去重（大小写/空白不敏感）。
enum MemoryCandidateParser {
    static let maximumCandidates = 5
    static let maximumContentLength = 4_000

    static func parse(_ raw: String) -> [MemoryCandidate] {
        guard let data = jsonData(from: raw),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        let array: [[String: Any]]
        if let list = object as? [[String: Any]] {
            array = list
        } else if let dict = object as? [String: Any],
                  let list = (dict["memories"] ?? dict["candidates"]) as? [[String: Any]] {
            array = list
        } else {
            return []
        }

        var seen = Set<String>()
        var result: [MemoryCandidate] = []
        for entry in array {
            guard result.count < maximumCandidates else { break }
            guard let candidate = candidate(from: entry) else { continue }
            let key = normalizedName(candidate.name)
            guard seen.insert(key).inserted else { continue }
            result.append(candidate)
        }
        return result
    }

    static func normalizedName(_ name: String) -> String {
        name.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    private static func candidate(from entry: [String: Any]) -> MemoryCandidate? {
        guard let rawType = (entry["type"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            let type = MemoryType(rawValue: rawType) else {
            return nil
        }
        let name = (entry["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let content = (entry["content"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty, !content.isEmpty else { return nil }

        let description = (entry["description"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let scope = (entry["scope"] as? String)
            .flatMap { MemoryScope(rawValue: $0.lowercased()) }

        return MemoryCandidate(
            type: type,
            name: String(name.prefix(120)),
            description: String(description.prefix(500)),
            content: String(content.prefix(maximumContentLength)),
            scope: scope
        )
    }

    /// 从可能包含围栏或前后说明文字的响应中取出 JSON 片段。
    private static func jsonData(from raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = trimmed.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: direct)) != nil {
            return direct
        }

        let candidates: [Character] = ["[", "{"]
        guard let start = trimmed.firstIndex(where: { candidates.contains($0) }) else {
            return nil
        }
        let closing: Character = trimmed[start] == "[" ? "]" : "}"
        guard let end = trimmed.lastIndex(of: closing), end > start else { return nil }
        return String(trimmed[start...end]).data(using: .utf8)
    }
}

/// 解析抽取请求的模型路由（#1321）。
///
/// 优先使用会话供应商声明的轻量任务模型（utility），缺失时回退会话主模型；
/// 两者都解析不到时不抽取。utility 由会话自身供应商解析，保证不跨供应商
/// 传递对话数据（#1157 决策）。
struct MemoryExtractionRoute: Equatable, Sendable {
    let providerID: String
    let modelID: String
    let modelName: String

    static func resolve(utility: MemoryExtractionRoute?, main: MemoryExtractionRoute?) -> MemoryExtractionRoute? {
        utility ?? main
    }
}

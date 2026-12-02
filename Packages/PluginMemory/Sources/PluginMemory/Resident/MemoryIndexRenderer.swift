import Foundation

/// 常驻记忆索引的渲染（#1321）。
///
/// 输出形如 MEMORY.md 的有界索引：每条记忆一行，全部条目不得超过 200 行；
/// 提供 token 预算时再按字符预算截断（约 4 字符/token）。
enum MemoryIndexRenderer {
    static let maximumLines = 200
    static let header = "## Memory Index\nThe following durable memories are on file. Use `recall_memory` to read one in full when it looks relevant."
    static let footer = "Call `recall_memory` with the matching name/id when a line is relevant to the current task."

    static func line(for item: MemoryItem) -> String {
        let description = item.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = description.isEmpty ? item.name : "\(item.name) — \(description)"
        return "- [\(item.type.rawValue)] \(summary)"
    }

    /// 渲染索引文本；没有条目时返回 `nil`（不产生任何注入）。
    static func render(items: [MemoryItem], budgetTokens: Int?) -> String? {
        guard !items.isEmpty else { return nil }

        let characterBudget = budgetTokens.map { max($0, 0) * 4 }
        let headerLines = header.components(separatedBy: "\n").count
        let entryLimit = max(0, maximumLines - headerLines - 2)

        var entries: [String] = []
        var truncated = 0
        // 已用字符数按 parts.joined(separator: "\n") 的实际长度累计。
        var used = header.count

        for item in items {
            guard entries.count < entryLimit else {
                truncated = items.count - entries.count
                break
            }
            let candidate = line(for: item)
            let extra = 1 + candidate.count
            if let characterBudget {
                // 预留可能的「还有 N 条」与尾注，保证最终文本不超预算。
                let remainingAfter = items.count - entries.count - 1
                let reserve = (remainingAfter > 0 ? 1 + "- ... and \(remainingAfter) more".count : 0)
                    + 1 + footer.count
                if used + extra + reserve > characterBudget {
                    truncated = items.count - entries.count
                    break
                }
            }
            entries.append(candidate)
            used += extra
        }

        guard !entries.isEmpty else { return nil }
        var parts = [header] + entries
        if truncated > 0 {
            let note = "- ... and \(truncated) more"
            if characterBudget == nil || used + 1 + note.count <= characterBudget! {
                parts.append(note)
                used += 1 + note.count
            }
        }
        if characterBudget == nil || used + 1 + footer.count <= characterBudget! {
            parts.append(footer)
        }
        return parts.joined(separator: "\n")
    }
}

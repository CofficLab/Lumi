import Foundation
import ProviderMessage

/// 常驻记忆上下文（#1321）：维护有界索引、回合开始的异步预取。
///
/// 所有读取都发生在注入前的缓存构建里；`willSendToLLM` 走同步查询，
/// 预取结果只有就绪才消费，永远不等待磁盘或模型。
@MainActor
final class MemoryResidentContext {
    static let prefetchLimit = 3
    static let prefetchedContentLimit = 800

    private struct ProjectCache {
        let items: [MemoryItem]
        let refreshedAt: Date
    }

    private let storage: MemoryFileStorage
    private let snapshot: (UUID) async -> [Message]
    private let projectPath: (UUID) async -> String?
    private let now: () -> Date
    private let ttl: TimeInterval

    private var caches: [String: ProjectCache] = [:]
    private var prefetched: [UUID: String] = [:]

    init(
        storage: MemoryFileStorage,
        snapshot: @escaping (UUID) async -> [Message],
        projectPath: @escaping (UUID) async -> String?,
        now: @escaping () -> Date = Date.init,
        ttl: TimeInterval = 60
    ) {
        self.storage = storage
        self.snapshot = snapshot
        self.projectPath = projectPath
        self.now = now
        self.ttl = ttl
    }

    /// 记忆发生写入/删除后调用，下次注入时重建索引。
    func invalidate() {
        caches.removeAll()
        prefetched.removeAll()
    }

    /// 当前会话可见的有界索引文本；无记忆时返回 `nil`。
    func indexText(for conversationID: UUID, budgetTokens: Int?) async -> String? {
        let cache = await projectCache(for: conversationID)
        return MemoryIndexRenderer.render(items: cache.items, budgetTokens: budgetTokens)
    }

    /// 回合开始时异步预取：按最新用户消息与索引条目的词面重叠挑出最相关的
    /// 几条，读取全文放进缓存。不阻塞回合，也不参与请求构建的等待。
    func prefetch(for conversationID: UUID) async {
        let cache = await projectCache(for: conversationID)
        guard !cache.items.isEmpty else { return }
        let messages = await snapshot(conversationID)
        let query = messages.last(where: { $0.role == .user && !$0.isError })?.content ?? ""
        let tokens = MemoryTokenMatcher.tokens(query)
        guard !tokens.isEmpty else { return }

        struct Scored {
            let item: MemoryItem
            let score: Int
        }
        let scored: [Scored] = cache.items.map { item in
            Scored(item: item, score: MemoryTokenMatcher.score(tokens, for: item))
        }
        let matched: [Scored] = scored.filter { $0.score > 0 }
        let sorted: [Scored] = matched.sorted { lhs, rhs in
            if lhs.score == rhs.score { return lhs.item.updatedAt > rhs.item.updatedAt }
            return lhs.score > rhs.score
        }
        let top: [Scored] = Array(sorted.prefix(Self.prefetchLimit))

        guard !top.isEmpty else { return }
        let text = top.map { entry -> String in
            let content: String = String(entry.item.content.prefix(Self.prefetchedContentLimit))
            return "[\(entry.item.type.rawValue)] \(entry.item.name) — \(entry.item.description)\n\(content)"
        }.joined(separator: "\n\n")
        prefetched[conversationID] = "## Relevant Memories (prefetched)\n\(text)"
    }

    /// 取出并清除某会话的预取结果；未就绪时返回 `nil`。
    func consumePrefetch(for conversationID: UUID) -> String? {
        prefetched.removeValue(forKey: conversationID)
    }

    // MARK: - Cache

    private func projectCache(for conversationID: UUID) async -> ProjectCache {
        let path = await projectPath(conversationID)
        let key = path ?? ""
        if let cached = caches[key], now().timeIntervalSince(cached.refreshedAt) < ttl {
            return cached
        }
        var items = (try? await storage.list(scope: .global, projectPath: nil)) ?? []
        if let path, !path.isEmpty {
            let projectItems = (try? await storage.list(scope: .project, projectPath: path)) ?? []
            let globalIDs = Set(items.map(\.id))
            items.append(contentsOf: projectItems.filter { !globalIDs.contains($0.id) })
        }
        items.sort { $0.updatedAt > $1.updatedAt }
        let cache = ProjectCache(items: items, refreshedAt: now())
        caches[key] = cache
        return cache
    }
}

/// 记忆预取用的词面匹配：ASCII 词 + CJK 二元组。
enum MemoryTokenMatcher {
    static func tokens(_ text: String) -> Set<String> {
        var result = Set<String>()
        let lower = text.lowercased()
        var asciiRun = ""
        var cjkRun: [Character] = []

        func flushASCII() {
            if asciiRun.count >= 2 { result.insert(asciiRun) }
            asciiRun = ""
        }
        func flushCJK() {
            if cjkRun.count == 1 { result.insert(String(cjkRun)) }
            if cjkRun.count >= 2 {
                for index in 0..<(cjkRun.count - 1) {
                    result.insert(String(cjkRun[index...index + 1]))
                }
            }
            cjkRun.removeAll()
        }

        for character in lower {
            if isCJK(character) {
                flushASCII()
                cjkRun.append(character)
            } else if character.isLetter || character.isNumber {
                flushCJK()
                asciiRun.append(character)
            } else {
                flushASCII()
                flushCJK()
            }
        }
        flushASCII()
        flushCJK()
        return result
    }

    static func score(_ query: Set<String>, for item: MemoryItem) -> Int {
        let haystack = tokens("\(item.name) \(item.description)")
        return query.intersection(haystack).count
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3040...0x30FF:
            return true
        default:
            return false
        }
    }
}

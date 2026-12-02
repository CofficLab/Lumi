import Foundation
import KitLLM
import os
import ProviderLifecycleHooks
import ProviderMessage

/// 回合结束后的后台记忆抽取调度（#1321）。
///
/// - 只在 `.completed` 回合触发；失败/取消/挂起不抽取。
/// - 同一会话快速连续结束多个回合时合并：进行中最多一个任务，
///   新回合只登记重跑标记，任务结束后再补跑一次。
/// - 失败不向上传播，重试有上限；抽取结果按名称去重，命中既有记忆时
///   更新原条目而不是新建。
@MainActor
final class MemoryExtractionScheduler {
    struct Route: Equatable, Sendable {
        let providerID: String
        let modelID: String
        let modelName: String
        let projectPath: String?
    }

    private static let logger = Logger(subsystem: "com.coffic.lumi.plugin.memory", category: "Extraction")
    nonisolated static let maximumAttempts = 2
    private static let existingListLimit = 100

    private let storage: MemoryFileStorage
    private let snapshot: (UUID) async -> [Message]
    private let resolveRoute: (UUID) async -> Route?
    private let complete: (LLMRequest) async throws -> LLMResponse
    private let didMutate: () -> Void

    private var inFlight: Set<UUID> = []
    private var rerunPending: [UUID: UUID] = [:]
    private var skipOnce: Set<UUID> = []
    private var running: [UUID: Task<Void, Never>] = [:]

    init(
        storage: MemoryFileStorage,
        snapshot: @escaping (UUID) async -> [Message],
        resolveRoute: @escaping (UUID) async -> Route?,
        complete: @escaping (LLMRequest) async throws -> LLMResponse,
        didMutate: @escaping () -> Void
    ) {
        self.storage = storage
        self.snapshot = snapshot
        self.resolveRoute = resolveRoute
        self.complete = complete
        self.didMutate = didMutate
    }

    /// 跳过指定会话下一次完成回合的自动抽取。
    func skipNextExtraction(conversationID: UUID) {
        skipOnce.insert(conversationID)
    }

    /// 回合结束入口。返回覆盖本次（及合并补跑）工作的任务，便于测试等待。
    @discardableResult
    func handleTurnFinished(_ context: TurnLifecycleContext) -> Task<Void, Never>? {
        guard context.endReason == .completed else { return nil }
        let conversationID = context.conversationID
        let turnID = context.turnID

        if skipOnce.remove(conversationID) != nil { return nil }

        if inFlight.contains(conversationID) {
            rerunPending[conversationID] = turnID
            return nil
        }

        inFlight.insert(conversationID)
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(conversationID: conversationID, turnID: turnID)
            while let nextTurn = self.rerunPending.removeValue(forKey: conversationID) {
                if self.skipOnce.remove(conversationID) != nil { break }
                await self.run(conversationID: conversationID, turnID: nextTurn)
            }
            self.inFlight.remove(conversationID)
            self.running[conversationID] = nil
        }
        running[conversationID] = task
        return task
    }

    // MARK: - Job

    private func run(conversationID: UUID, turnID: UUID) async {
        let all = await snapshot(conversationID)
        let turnMessages = all.filter { $0.turnID == turnID }
        guard MemoryExtractionPrompt.isSubstantive(turnMessages) else { return }
        guard let route = await resolveRoute(conversationID) else { return }

        let texts = MemoryExtractionPrompt.turnTexts(turnMessages)
        var input = MemoryExtractionPrompt.input(userText: texts.user, assistantText: texts.assistant)
        if let existing = await existingList(route: route) {
            input += "\n\nExisting memories:\n\(existing)"
        }
        let request = LLMRequest(
            conversationID: conversationID,
            providerID: route.providerID,
            modelID: LLMModelID(providerID: route.providerID, modelID: route.modelID),
            messages: [
                LLMMessage(role: .system, content: MemoryExtractionPrompt.systemPrompt),
                LLMMessage(role: .user, content: input),
            ],
            model: route.modelName
        )

        var response: LLMResponse?
        for attempt in 1...Self.maximumAttempts {
            do {
                response = try await complete(request)
                break
            } catch {
                if attempt == Self.maximumAttempts {
                    Self.logger.error("Memory extraction failed after \(attempt) attempts: \(error.localizedDescription)")
                    return
                }
            }
        }
        guard let response else { return }

        let candidates = MemoryCandidateParser.parse(response.content)
        guard !candidates.isEmpty else { return }
        let saved = await save(candidates, route: route)
        if saved > 0 { didMutate() }
    }

    private func save(_ candidates: [MemoryCandidate], route: Route) async -> Int {
        var existingByScope: [MemoryScope: [MemoryItem]] = [:]
        var saved = 0

        for candidate in candidates {
            let scope = resolvedScope(for: candidate, projectPath: route.projectPath)
            if existingByScope[scope] == nil {
                existingByScope[scope] = (try? await storage.list(
                    scope: scope,
                    projectPath: scope == .project ? route.projectPath : nil
                )) ?? []
            }
            let normalized = MemoryCandidateParser.normalizedName(candidate.name)
            let existing = existingByScope[scope]?.first {
                MemoryCandidateParser.normalizedName($0.name) == normalized
            }
            let id = existing?.id ?? Self.automaticID(for: candidate.name)
            do {
                _ = try await storage.save(
                    id: id,
                    type: candidate.type,
                    name: candidate.name,
                    description: candidate.description,
                    content: candidate.content,
                    scope: scope,
                    projectPath: scope == .project ? route.projectPath : nil
                )
                saved += 1
                if existing == nil {
                    existingByScope[scope]?.append(MemoryItem(
                        id: id,
                        type: candidate.type,
                        name: candidate.name,
                        description: candidate.description,
                        content: candidate.content,
                        filePath: ""
                    ))
                }
            } catch {
                Self.logger.error("Failed to save extracted memory \(id): \(error.localizedDescription)")
            }
        }
        return saved
    }

    private func existingList(route: Route) async -> String? {
        var items = (try? await storage.list(scope: .global, projectPath: nil)) ?? []
        if let path = route.projectPath, !path.isEmpty {
            items += (try? await storage.list(scope: .project, projectPath: path)) ?? []
        }
        guard !items.isEmpty else { return nil }
        return items
            .prefix(Self.existingListLimit)
            .map(MemoryIndexRenderer.line(for:))
            .joined(separator: "\n")
    }

    private func resolvedScope(for candidate: MemoryCandidate, projectPath: String?) -> MemoryScope {
        if let explicit = candidate.scope { return explicit }
        switch candidate.type {
        case .user, .feedback:
            return .global
        case .project, .reference:
            return projectPath?.isEmpty == false ? .project : .global
        }
    }

    /// 由名称派生稳定 ID：同一名称后续抽取覆盖同一文件，而不是不断新建。
    static func automaticID(for name: String) -> String {
        let normalized = MemoryCandidateParser.normalizedName(name)
        var slug = ""
        for character in normalized.lowercased() {
            if character.isLetter || character.isNumber || character == "-" {
                slug.append(character)
            } else {
                slug.append("-")
            }
        }
        slug = slug.replacingOccurrences(of: "--", with: "-")
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        if slug.isEmpty { slug = "entry" }
        slug = String(slug.prefix(40))

        var hash: UInt64 = 5381
        for byte in normalized.utf8 {
            hash = (hash &* 33) ^ UInt64(byte)
        }
        return "auto-\(slug)-\(String(hash, radix: 16))"
    }
}

import Foundation
import ProviderConversation
import ProviderMessage
import Testing
@testable import PluginMessageManager

/// `hasEarlierMessages` 窄探测（不物化正文、不解 JSON）的正确性与锁契约回归。
@MainActor
@Suite("MessageStore hasEarlier 窄探测")
struct MessageStoreHasEarlierProbeTests {
    private final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Bool?

        func set(_ newValue: Bool) {
            lock.lock()
            value = newValue
            lock.unlock()
        }

        var current: Bool? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private func makeStore() throws -> (MessageStore, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MessageHasEarlierProbe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (try MessageStore(databaseRootURL: directory), directory)
    }

    private func insertBatch(_ store: MessageStore, _ messages: [Message]) throws {
        let result = try store.importMessages(messages, existingIDs: [])
        #expect(result.inserted == messages.count)
    }

    @Test("hasEarlierMessages 跨游标与工具过滤与分页结果完全一致")
    func hasEarlierProbeMatchesLegacyFetchAcrossCursorsAndToolFilter() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let convA = UUID()
        let convB = UUID()

        var messagesA: [Message] = []
        for index in 0..<40 {
            let role: MessageRole = index % 5 == 0 ? .tool : (index.isMultiple(of: 2) ? .user : .assistant)
            messagesA.append(Message(
                conversationID: convA,
                role: role,
                content: "A-\(index) " + String(repeating: "长正文", count: 50),
                createdAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index / 4))
            ))
        }
        var messagesB: [Message] = []
        for index in 0..<20 {
            messagesB.append(Message(
                conversationID: convB,
                role: .user,
                content: "B-\(index)",
                createdAt: Date(timeIntervalSince1970: 1_700_000_500 + Double(index))
            ))
        }
        try insertBatch(store, messagesA + messagesB)

        let allPivots = messagesA + messagesB
        for flag in [true, false] {
            let expectedNilPivot = store.fetchMessagePage(
                conversationId: convA,
                limit: 11,
                beforeMessageID: nil,
                includesToolMessages: flag
            ).count > 10
            #expect(
                store.hasEarlierMessages(
                    conversationId: convA,
                    beforeMessageID: nil,
                    includesToolMessages: flag
                ) == expectedNilPivot
            )

            for pivot in allPivots {
                let legacyBool = !store.fetchMessagePage(
                    conversationId: convA,
                    limit: 1,
                    beforeMessageID: pivot.id,
                    includesToolMessages: flag
                ).isEmpty
                let actual = store.hasEarlierMessages(
                    conversationId: convA,
                    beforeMessageID: pivot.id,
                    includesToolMessages: flag
                )
                #expect(actual == legacyBool, "pivot=\(pivot.id) includesTool=\(flag)")
            }

            #expect(!store.hasEarlierMessages(
                conversationId: convA,
                beforeMessageID: UUID(),
                includesToolMessages: flag
            ))
            let emptyConversation = UUID()
            #expect(!store.hasEarlierMessages(
                conversationId: emptyConversation,
                beforeMessageID: nil,
                includesToolMessages: flag
            ))
            #expect(!store.hasEarlierMessages(
                conversationId: emptyConversation,
                beforeMessageID: messagesA[0].id,
                includesToolMessages: flag
            ))
        }
    }

    @Test("hasEarlierMessages 在 10/11 条边界与纯工具消息过滤下结果正确")
    func hasEarlierProbeTenElevenBoundaryAndToolOnlyExclusion() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let conv = UUID()
        let toolOnlyConv = UUID()

        let nonTools = (0..<10).map { index in
            Message(
                conversationID: conv,
                role: .assistant,
                content: "non-tool-\(index)",
                createdAt: Date(timeIntervalSince1970: 1_000 + Double(index))
            )
        }
        let tools = (0..<10).map { index in
            Message(
                conversationID: conv,
                role: .tool,
                content: "tool-\(index)",
                createdAt: Date(timeIntervalSince1970: 2_000 + Double(index))
            )
        }
        let toolOnly = (0..<5).map { index in
            Message(
                conversationID: toolOnlyConv,
                role: .tool,
                content: "only-tool-\(index)",
                createdAt: Date(timeIntervalSince1970: 3_000 + Double(index))
            )
        }
        try insertBatch(store, nonTools + tools + toolOnly)

        #expect(!store.hasEarlierMessages(conversationId: conv, beforeMessageID: nil, includesToolMessages: false))
        #expect(store.hasEarlierMessages(conversationId: conv, beforeMessageID: nil, includesToolMessages: true))

        #expect(!store.hasEarlierMessages(conversationId: conv, beforeMessageID: nonTools[0].id, includesToolMessages: false))
        #expect(!store.hasEarlierMessages(conversationId: conv, beforeMessageID: nonTools[0].id, includesToolMessages: true))
        #expect(store.hasEarlierMessages(conversationId: conv, beforeMessageID: nonTools[1].id, includesToolMessages: false))
        #expect(store.hasEarlierMessages(conversationId: conv, beforeMessageID: tools[0].id, includesToolMessages: false))

        #expect(!store.hasEarlierMessages(conversationId: toolOnlyConv, beforeMessageID: nil, includesToolMessages: false))
        #expect(!store.hasEarlierMessages(conversationId: toolOnlyConv, beforeMessageID: nil, includesToolMessages: true))
        #expect(!store.hasEarlierMessages(
            conversationId: toolOnlyConv,
            beforeMessageID: toolOnly[4].id,
            includesToolMessages: false
        ))
        #expect(store.hasEarlierMessages(
            conversationId: toolOnlyConv,
            beforeMessageID: toolOnly[4].id,
            includesToolMessages: true
        ))

        let extra = Message(
            conversationID: conv,
            role: .user,
            content: "non-tool-extra",
            createdAt: Date(timeIntervalSince1970: 1_010)
        )
        try insertBatch(store, [extra])
        #expect(store.hasEarlierMessages(conversationId: conv, beforeMessageID: nil, includesToolMessages: false))
    }

    @Test("hasEarlierMessages 仍与存储写操作互斥持锁不丢更新")
    func hasEarlierProbeStillSerializesThroughStoreLock() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let conv = UUID()
        try insertBatch(store, (0..<15).map { index in
            Message(
                conversationID: conv,
                role: .user,
                content: "m-\(index)",
                createdAt: Date(timeIntervalSince1970: 1_700_100_000 + Double(index))
            )
        })

        let acquired = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let lockerDone = DispatchSemaphore(value: 0)
        let probeDone = DispatchSemaphore(value: 0)
        let resultBox = ResultBox()

        Thread.detachNewThread {
            store.lock.lock()
            acquired.signal()
            _ = release.wait(timeout: .now() + 10)
            store.lock.unlock()
            lockerDone.signal()
        }

        #expect(acquired.wait(timeout: .now() + 5) == .success)
        Thread.detachNewThread {
            let value = store.hasEarlierMessages(
                conversationId: conv,
                beforeMessageID: nil,
                includesToolMessages: false
            )
            resultBox.set(value)
            probeDone.signal()
        }

        Thread.sleep(forTimeInterval: 0.08)
        #expect(probeDone.wait(timeout: .now()) == .timedOut, "外部持锁期间探测不得绕过 store.lock 提前完成")

        release.signal()
        #expect(lockerDone.wait(timeout: .now() + 5) == .success)
        #expect(probeDone.wait(timeout: .now() + 5) == .success)
        #expect(resultBox.current == true)
    }
}

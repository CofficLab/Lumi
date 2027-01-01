import Foundation
import ProviderConversation
import Testing
@testable import PluginConversationList

private func summary(_ id: UUID, at date: Date, title: String = "T", createdAt: Date? = nil) -> ConversationSummary {
    ConversationSummary(
        id: id, title: title, createdAt: createdAt ?? date, updatedAt: date,
        lastMessageAt: date, projectPath: nil
    )
}

@Test func initialBaselineKeepsSnapshotOrder() {
    var order = ConversationStableOrder()
    let a = UUID(), b = UUID(), c = UUID()
    let snapshot = [
        summary(a, at: Date(timeIntervalSince1970: 30)),
        summary(b, at: Date(timeIntervalSince1970: 20)),
        summary(c, at: Date(timeIntervalSince1970: 10)),
    ]

    let merged = order.mergeReload(snapshot: snapshot, current: [], scopePath: nil)
    #expect(merged.map(\.id) == [a, b, c])
}

@Test func existingItemsKeepRelativeOrderWhileUpdatingFields() {
    var order = ConversationStableOrder()
    let a = UUID(), b = UUID(), c = UUID()
    let base = Date(timeIntervalSince1970: 100)
    let initial = [
        summary(c, at: base.addingTimeInterval(2)),
        summary(b, at: base.addingTimeInterval(1)),
        summary(a, at: base),
    ]
    _ = order.mergeReload(snapshot: initial, current: [], scopePath: nil)

    // 存储层顺序已因新消息变成 [A, C, B]，且 A 的标题也变了：顺序不动，字段更新。
    let snapshot = [
        summary(a, at: base.addingTimeInterval(300), title: "Renamed"),
        summary(c, at: base.addingTimeInterval(200)),
        summary(b, at: base.addingTimeInterval(50)),
    ]
    let current = [
        summary(c, at: base.addingTimeInterval(2)),
        summary(b, at: base.addingTimeInterval(1)),
        summary(a, at: base),
    ]
    let merged = order.mergeReload(snapshot: snapshot, current: current, scopePath: nil)
    #expect(merged.map(\.id) == [c, b, a])
    #expect(merged.last?.title == "Renamed")
    #expect(merged.last?.lastMessageAt == base.addingTimeInterval(300))
}

@Test func newlyCreatedItemsInsertAtTopNewestFirst() {
    var order = ConversationStableOrder()
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
    let base = Date(timeIntervalSince1970: 100)
    let initial = [
        summary(b, at: base.addingTimeInterval(1)),
        summary(a, at: base),
    ]
    var current = order.mergeReload(snapshot: initial, current: [], scopePath: nil)

    let afterD = [
        summary(d, at: base.addingTimeInterval(30)),
        summary(b, at: base.addingTimeInterval(1)),
        summary(a, at: base),
    ]
    current = order.mergeReload(snapshot: afterD, current: current, scopePath: nil)
    #expect(current.map(\.id) == [d, b, a])

    // D 和 A 同时来新消息，只新建 E：E 插到最前，其余顺序仍不变。
    let afterE = [
        summary(e, at: base.addingTimeInterval(60)),
        summary(a, at: base.addingTimeInterval(55)),
        summary(d, at: base.addingTimeInterval(50)),
        summary(b, at: base.addingTimeInterval(1)),
    ]
    current = order.mergeReload(snapshot: afterE, current: current, scopePath: nil)
    #expect(current.map(\.id) == [e, d, b, a])
}

@Test func nextPageItemsAreKnownAndNeverPromotedOnReload() {
    var order = ConversationStableOrder()
    let base = Date(timeIntervalSince1970: 100)
    let page1 = (0..<40).map { summary(UUID(), at: base.addingTimeInterval(-Double($0))) }
    // 第二页项创建时间晚于首屏水位线（创建后一直安静所以排在第二页），之后收到新消息也不能顶到第一。
    let page2 = (40..<45).map {
        summary(UUID(), at: base.addingTimeInterval(-Double($0)), createdAt: base.addingTimeInterval(5))
    }

    var current = order.mergeReload(snapshot: page1, current: [], scopePath: nil)
    current = order.appendNextPage(page2, to: current)
    #expect(current.count == 45)

    // page2 的第一条后来 lastMessageAt 变成最新，存储层顺序也变了，但它仍在原位。
    var refreshedLast = page2[0]
    refreshedLast.lastMessageAt = base.addingTimeInterval(999)
    refreshedLast.updatedAt = base.addingTimeInterval(999)
    let snapshot = [refreshedLast] + page1 + Array(page2.dropFirst())
    let merged = order.mergeReload(snapshot: snapshot, current: current, scopePath: nil)
    #expect(merged.map(\.id) == current.map(\.id))
}

@Test func appendNextPageDeduplicatesAgainstCurrent() {
    var order = ConversationStableOrder()
    let base = Date(timeIntervalSince1970: 100)
    let a = summary(UUID(), at: base)
    let b = summary(UUID(), at: base.addingTimeInterval(-1))

    var current = order.mergeReload(snapshot: [a], current: [], scopePath: nil)
    current = order.appendNextPage([a, b, b], to: current)
    #expect(current.map(\.id) == [a.id, b.id])
}

@Test func deletedItemsDropOutWithoutMovingOthersAndScopeSwitchRebuildsBaseline() {
    var order = ConversationStableOrder()
    let base = Date(timeIntervalSince1970: 100)
    let a = summary(UUID(), at: base)
    let b = summary(UUID(), at: base.addingTimeInterval(-1))
    let c = summary(UUID(), at: base.addingTimeInterval(-2))

    var current = order.mergeReload(snapshot: [c, b, a], current: [], scopePath: "/p1")
    current = order.mergeReload(snapshot: [b, a], current: current, scopePath: "/p1")
    #expect(current.map(\.id) == [b.id, a.id])

    // 切到另一个项目作用域：按新项目默认顺序重建基准，不继承旧列表。
    current = order.mergeReload(snapshot: [c, a], current: current, scopePath: "/p2")
    #expect(current.map(\.id) == [c.id, a.id])
}

@Test func unseenOlderItemEnteringWindowAfterDeletionGoesToBottomNotTop() {
    var order = ConversationStableOrder()
    let base = Date(timeIntervalSince1970: 1_000)
    let page1 = (0..<40).map { summary(UUID(), at: base.addingTimeInterval(-Double($0))) }

    var current = order.mergeReload(snapshot: page1, current: [], scopePath: nil)
    #expect(current.map(\.id) == page1.map(\.id))

    // 删除 page1[5] 后，原本在第 41 位的旧历史项（创建时间更早、未见过）进入首屏窗口。
    let old41 = summary(UUID(), at: base.addingTimeInterval(-40))
    let snapshot = Array(page1[0...4]) + Array(page1[6...39]) + [old41]
    current = order.mergeReload(snapshot: snapshot, current: current, scopePath: nil)

    #expect(current.map(\.id) == snapshot.map(\.id))
    #expect(current.first?.id == page1[0].id)
    #expect(current.last?.id == old41.id)
}

@Test func newItemInsertsAtTopWhileUnseenOlderItemStaysAtBottom() {
    var order = ConversationStableOrder()
    let base = Date(timeIntervalSince1970: 1_000)
    let a = summary(UUID(), at: base)
    let b = summary(UUID(), at: base.addingTimeInterval(-10))
    var current = order.mergeReload(snapshot: [a, b], current: [], scopePath: nil)

    let unseenOlder = summary(UUID(), at: base.addingTimeInterval(-5))
    let newChat = summary(UUID(), at: base.addingTimeInterval(50))
    current = order.mergeReload(snapshot: [newChat, unseenOlder, a, b], current: current, scopePath: nil)

    #expect(current.map(\.id) == [newChat.id, a.id, b.id, unseenOlder.id])
}

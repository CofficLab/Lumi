import Foundation
import ProviderConversation

/// 会话列表稳定顺序：已显示对话的相对位置一旦排定就不再改变，
/// 只有新建对话插入顶部；切换项目作用域时按存储层顺序重建基准。
///
/// 新消息、`lastMessageAt` / `updatedAt` 刷新、后台回合开始或结束、
/// 用户点击查看都不会改变已显示对话的相对位置，避免行在鼠标下移动。
struct ConversationStableOrder {
    private var knownIDs: Set<UUID> = []
    private var createdAtWatermark: Date?
    private var scopePath: String?
    private var hasBaseline = false

    /// 合并一次刷新快照。`snapshot` 必须是存储层默认顺序（`lastMessageAt` 降序）的分页结果。
    /// 返回值始终是 `snapshot` 的子集，保证分页游标（`snapshot.last`）与已显示尾部一致。
    mutating func mergeReload(
        snapshot: [ConversationSummary],
        current: [ConversationSummary],
        scopePath: String?
    ) -> [ConversationSummary] {
        guard hasBaseline, scopePath == self.scopePath else {
            self.scopePath = scopePath
            hasBaseline = true
            knownIDs = Set(snapshot.map(\.id))
            createdAtWatermark = snapshot.map(\.createdAt).max()
            return snapshot
        }

        let snapshotByID = Dictionary(
            snapshot.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        // 用创建时间水位线区分「新建对话」与因上方删除/窗口变化刚进入快照的旧历史项：
        // 后者创建时间早于水位线，绝不能顶到第一行。
        let newItems = snapshot.filter { item in
            !knownIDs.contains(item.id)
                && (createdAtWatermark.map { watermark in item.createdAt > watermark } ?? true)
        }
        let newIDs = Set(newItems.map(\.id))
        let keptItems: [ConversationSummary] = current.compactMap { snapshotByID[$0.id] }
        let keptIDs = Set(keptItems.map(\.id))
        // 已见过（或更早创建）但因窗口变化重新进入快照的对话放在尾部，不挤占已有行位置。
        let returningItems = snapshot.filter { !newIDs.contains($0.id) && !keptIDs.contains($0.id) }

        knownIDs.formUnion(snapshot.map(\.id))
        let merged = newItems + keptItems + returningItems
        if let newest = merged.map(\.createdAt).max() {
            createdAtWatermark = createdAtWatermark.map { max($0, newest) } ?? newest
        }
        return merged
    }

    /// 翻页追加到列表底部。只对当前已显示 ID 去重（曾被挤出窗口的行允许翻页回到尾部），
    /// 新页 ID 同时记入 `knownIDs`，避免下次刷新被误判为新建对话而顶到顶部。
    mutating func appendNextPage(
        _ page: [ConversationSummary],
        to current: [ConversationSummary]
    ) -> [ConversationSummary] {
        var presentIDs = Set(current.map(\.id))
        let additions = page.filter { presentIDs.insert($0.id).inserted }
        knownIDs.formUnion(page.map(\.id))
        return current + additions
    }
}

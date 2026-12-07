import Foundation

/// 下载队列的纯状态机。
///
/// 抽取出来是为了让「开始新下载不会顶掉进行中的下载」这条不变量可以被
/// 确定性测试覆盖：真实的下载要联网、要落盘，无法在单测里稳定复现，
/// 但队列本身的排队、去重与恢复顺序是纯数据操作。
struct MLXDownloadQueue: Equatable, Sendable {
    private(set) var pending: [String] = []

    var isEmpty: Bool { pending.isEmpty }

    func contains(_ modelID: String) -> Bool {
        pending.contains(modelID)
    }

    /// 入队；已在队列中则不重复排队。
    mutating func enqueue(_ modelID: String) {
        guard !pending.contains(modelID) else { return }
        pending.append(modelID)
    }

    /// 插回队首，用于恢复被暂停的下载。
    ///
    /// 暂停的模型优先于后来排队的模型：用户明确表达过「先把这个下完」。
    mutating func requeueFirst(_ modelID: String) {
        pending.removeAll { $0 == modelID }
        pending.insert(modelID, at: 0)
    }

    /// 取出队首；队列为空时返回 `nil`。
    mutating func dequeue() -> String? {
        guard !pending.isEmpty else { return nil }
        return pending.removeFirst()
    }

    mutating func removeAll() {
        pending.removeAll()
    }
}

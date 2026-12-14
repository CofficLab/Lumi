import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 下载队列的排队语义。
///
/// 这些不变量直接对应一条用户可见的承诺：**开始下载第二个模型不会顶掉第一个**。
/// 回归的代价是用户点了两次下载，第一个模型的进度凭空消失。
@Suite("MLX 下载队列")
struct MLXDownloadQueueTests {

    @Test("新队列为空")
    func startsEmpty() {
        var queue = MLXDownloadQueue()
        #expect(queue.isEmpty)
        #expect(queue.dequeue() == nil)
    }

    @Test("按入队顺序先进先出")
    func dequeuesInFIFOOrder() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.enqueue("c")
        #expect(queue.dequeue() == "a")
        #expect(queue.dequeue() == "b")
        #expect(queue.dequeue() == "c")
        #expect(queue.dequeue() == nil)
    }

    @Test("同一模型重复入队只排一次")
    func enqueueDeduplicates() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("a")
        #expect(queue.pending == ["a"])
    }

    @Test("重复入队不改变原有位置")
    func duplicateEnqueueKeepsPosition() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.enqueue("a")
        #expect(queue.pending == ["a", "b"])
    }

    @Test("恢复暂停的下载时插回队首")
    func requeueFirstMovesToFront() {
        var queue = MLXDownloadQueue()
        queue.enqueue("b")
        queue.enqueue("c")
        queue.requeueFirst("a")
        #expect(queue.pending == ["a", "b", "c"])
    }

    @Test("恢复已在队列中的模型不会留下重复项")
    func requeueFirstDeduplicates() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.requeueFirst("b")
        #expect(queue.pending == ["b", "a"])
    }

    @Test("恢复队首模型保持原位")
    func requeueFirstOnHeadIsStable() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.requeueFirst("a")
        #expect(queue.pending == ["a", "b"])
    }

    @Test("取消会清空整个队列")
    func removeAllClearsQueue() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        queue.removeAll()
        #expect(queue.isEmpty)
    }

    @Test("contains 反映当前排队情况")
    func containsTracksMembership() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        #expect(queue.contains("a"))
        #expect(!queue.contains("b"))
        _ = queue.dequeue()
        #expect(!queue.contains("a"))
    }

    @Test("取出后队列长度递减")
    func dequeueShrinksQueue() {
        var queue = MLXDownloadQueue()
        queue.enqueue("a")
        queue.enqueue("b")
        #expect(queue.pending.count == 2)
        _ = queue.dequeue()
        #expect(queue.pending.count == 1)
    }
}

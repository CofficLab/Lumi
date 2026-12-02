import Foundation
import Testing

@testable import PluginMemory

/// 锁定 #1321 常驻索引的有界渲染。
@Suite("Memory Index Rendering")
struct MemoryIndexRenderingTests {

    private func item(
        _ name: String,
        type: MemoryType = .user,
        description: String = "desc",
        updatedAt: Date = Date()
    ) -> MemoryItem {
        MemoryItem(
            id: name, type: type, name: name, description: description,
            content: "body", updatedAt: updatedAt, filePath: "/tmp/\(name).md"
        )
    }

    @Test("空记忆列表不产生索引")
    func returnsNilWhenEmpty() {
        #expect(MemoryIndexRenderer.render(items: [], budgetTokens: nil) == nil)
    }

    @Test("索引总行数不超过 200 行，并提示剩余条数")
    func capsAt200Lines() throws {
        let items = (1...250).map { item("memory-\($0)") }
        let text = try #require(MemoryIndexRenderer.render(items: items, budgetTokens: nil))
        let lines = text.components(separatedBy: "\n")
        #expect(lines.count <= MemoryIndexRenderer.maximumLines)
        let rendered = lines.filter { $0.hasPrefix("- [") }.count
        #expect(rendered < items.count)
        #expect(text.contains("- ... and \(items.count - rendered) more"))
    }

    @Test("提供 token 预算时按字符预算截断")
    func truncatesToTokenBudget() throws {
        let items = (1...50).map { _ in item(String(repeating: "x", count: 80)) }
        let budget = 120
        let text = try #require(MemoryIndexRenderer.render(items: items, budgetTokens: budget))
        #expect(text.count <= budget * 4)
        #expect(text.contains("more"))
    }

    @Test("索引行包含类型、名称与描述")
    func lineUsesTypeAndDescription() {
        let line = MemoryIndexRenderer.line(for: item("Editor choice", type: .feedback, description: "be direct"))
        #expect(line == "- [feedback] Editor choice — be direct")
    }

    @Test("描述为空时索引行只显示名称")
    func skipsDescriptionWhenEmpty() {
        let line = MemoryIndexRenderer.line(for: item("OnlyName", description: ""))
        #expect(line == "- [user] OnlyName")
    }
}

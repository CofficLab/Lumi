import Foundation
import Testing

@testable import PluginMemory

/// 锁定 #1321 抽取输出解析与路由选择。
@Suite("Memory Extraction Parsing")
struct MemoryExtractionParsingTests {

    @Test("裸 JSON 数组正常解析")
    func parsesPlainJSONArray() {
        let raw = """
        [{"type":"user","name":"Editor choice","description":"prefers VS Code","content":"Uses VS Code."}]
        """
        let candidates = MemoryCandidateParser.parse(raw)
        #expect(candidates.count == 1)
        #expect(candidates.first?.type == .user)
        #expect(candidates.first?.name == "Editor choice")
        #expect(candidates.first?.scope == nil)
    }

    @Test("带 ```json 围栏与说明文字的输出也能解析")
    func parsesFencedJSON() {
        let raw = """
        Here you go:
        ```json
        [{"type":"project","name":"Build gate","description":"arm64 build","content":"Build with arm64 only.","scope":"project"}]
        ```
        """
        let candidates = MemoryCandidateParser.parse(raw)
        #expect(candidates.count == 1)
        #expect(candidates.first?.type == .project)
        #expect(candidates.first?.scope == .project)
    }

    @Test("包一层 memories 对象也能解析")
    func parsesWrappedMemoriesObject() {
        let raw = """
        {"memories":[{"type":"feedback","name":"Tone","description":"be direct","content":"Be concise."}]}
        """
        #expect(MemoryCandidateParser.parse(raw).count == 1)
    }

    @Test("非法类型、空名称与空正文的候选项被丢弃")
    func dropsInvalidEntries() {
        let raw = """
        [
          {"type":"unknown","name":"a","content":"x"},
          {"type":"user","name":"","content":"x"},
          {"type":"user","name":"b","content":"   "},
          {"type":"user","name":"c","content":"ok"}
        ]
        """
        let candidates = MemoryCandidateParser.parse(raw)
        #expect(candidates.map(\.name) == ["c"])
    }

    @Test("同批内同名候选按大小写/空白归一去重")
    func dedupesByNormalizedName() {
        let raw = """
        [
          {"type":"user","name":"Editor  Choice","content":"a"},
          {"type":"user","name":"editor choice","content":"b"}
        ]
        """
        let candidates = MemoryCandidateParser.parse(raw)
        #expect(candidates.count == 1)
        #expect(candidates.first?.content == "a")
    }

    @Test("单次抽取最多保留 5 条候选")
    func capsAtFiveCandidates() {
        let items = (1...8).map { "{\"type\":\"user\",\"name\":\"n\($0)\",\"content\":\"c\"}" }
        let candidates = MemoryCandidateParser.parse("[\(items.joined(separator: ","))]")
        #expect(candidates.count == MemoryCandidateParser.maximumCandidates)
    }

    @Test("路由优先选择 utility 模型")
    func routePrefersUtilityOverMain() {
        let utility = MemoryExtractionRoute(providerID: "p", modelID: "flash", modelName: "flash")
        let main = MemoryExtractionRoute(providerID: "p", modelID: "pro", modelName: "pro")
        #expect(MemoryExtractionRoute.resolve(utility: utility, main: main) == utility)
    }

    @Test("utility 缺失时回退主模型")
    func routeFallsBackToMain() {
        let main = MemoryExtractionRoute(providerID: "p", modelID: "pro", modelName: "pro")
        #expect(MemoryExtractionRoute.resolve(utility: nil, main: main) == main)
    }

    @Test("全部路由缺失时返回 nil，不抽取")
    func routeNilWhenNeither() {
        #expect(MemoryExtractionRoute.resolve(utility: nil, main: nil) == nil)
    }
}

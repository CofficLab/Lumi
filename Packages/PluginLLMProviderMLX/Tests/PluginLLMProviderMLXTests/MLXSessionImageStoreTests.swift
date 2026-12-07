import Foundation
import KitLLM
import Testing
@testable import PluginLLMProviderMLX

/// 会话级图片临时文件。
///
/// `ChatSession` 把带图消息留在 transcript 里，命中的后续轮次仍要按 URL 重新渲染
/// 提示词，因此文件必须活过单次请求，且**同一张图在多轮追加后必须仍指向同一个文件**。
/// 文件名若改用切片内下标，第二轮追加会把第一轮的图覆盖成别的内容。
@Suite("MLX 会话图片临时文件")
struct MLXSessionImageStoreTests {

    private let png = MessageImage(data: Data(repeating: 0x42, count: 16), mimeType: "image/png")
    private let jpeg = MessageImage(data: Data(repeating: 0x43, count: 16), mimeType: "image/jpeg")

    @Test("文件名以全局下标为基准，多轮追加时同一张图复用同一文件")
    func fileNamesFollowGlobalIndex() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [
            LLMMessage(role: .user, content: "第一轮", images: [png]),
            LLMMessage(role: .assistant, content: "好的"),
            LLMMessage(role: .user, content: "第二轮", images: [jpeg]),
        ]

        let firstTurn = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)
        let secondTurn = try store.makeImageURLs(messages: messages[2..<3], startingAt: 2)

        let firstURL = try #require(firstTurn[0]?.first)
        let secondURL = try #require(secondTurn[0]?.first)
        #expect(firstURL.lastPathComponent == "0-0.png")
        #expect(secondURL.lastPathComponent == "2-0.jpg")
        #expect(try Data(contentsOf: firstURL) == png.data)
        #expect(try Data(contentsOf: secondURL) == jpeg.data)
    }

    @Test("同一张图在后续轮次仍指向首次写入的文件")
    func repeatedTurnReusesSameFile() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [LLMMessage(role: .user, content: "第一轮", images: [png])]

        let first = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)
        let second = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)

        #expect(first[0] == second[0])
    }

    @Test("已写过的文件不重复写入")
    func alreadyWrittenFileIsNotRewritten() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [LLMMessage(role: .user, content: "第一轮", images: [png])]

        let urls = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)
        let url = try #require(urls[0]?.first)
        let marker = Data(repeating: 0x7F, count: 4)
        try marker.write(to: url, options: .atomic)

        _ = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)

        #expect(try Data(contentsOf: url) == marker)
    }

    @Test("扩展名跟随 mimeType，未知类型按 jpg 落盘")
    func extensionFollowsMimeType() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [
            LLMMessage(role: .user, content: "混合", images: [
                png,
                jpeg,
                MessageImage(data: Data(repeating: 0x44, count: 8), mimeType: "image/webp"),
            ]),
        ]

        let urls = try store.makeImageURLs(messages: messages[0..<1], startingAt: 0)
        let written = try #require(urls[0])

        #expect(written.map(\.lastPathComponent) == ["0-0.png", "0-1.jpg", "0-2.jpg"])
    }

    @Test("只有 user 消息产生条目，键为切片内下标")
    func onlyUserMessagesProduceEntries() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [
            LLMMessage(role: .system, content: "系统"),
            LLMMessage(role: .assistant, content: "回答", images: [png]),
            LLMMessage(role: .user, content: "提问", images: [png]),
        ]

        let urls = try store.makeImageURLs(messages: messages[0..<3], startingAt: 0)

        #expect(urls.keys.sorted() == [2])
        #expect(try #require(urls[2]).first?.lastPathComponent == "2-0.png")
    }

    @Test("没有图片的消息不产生条目")
    func messagesWithoutImagesProduceNoEntries() throws {
        let store = try MLXSessionImageStore.make()
        defer { store.remove() }
        let messages: [LLMMessage] = [
            LLMMessage(role: .user, content: "纯文本"),
            LLMMessage(role: .assistant, content: "回答"),
        ]

        let urls = try store.makeImageURLs(messages: messages[0..<2], startingAt: 0)

        #expect(urls.isEmpty)
    }

    @Test("每个 store 使用独立目录，remove 后目录消失")
    func storesAreIsolatedAndRemovable() throws {
        let first = try MLXSessionImageStore.make()
        let second = try MLXSessionImageStore.make()

        #expect(first.directory != second.directory)
        #expect(FileManager.default.fileExists(atPath: first.directory.path))

        first.remove()
        second.remove()

        #expect(!FileManager.default.fileExists(atPath: first.directory.path))
        #expect(!FileManager.default.fileExists(atPath: second.directory.path))
    }
}

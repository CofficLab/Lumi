import Foundation
import ProviderNetwork
import Testing
@testable import PluginNetworkManager

private final class SSEEventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ event: String) {
        lock.lock()
        storage.append(event)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// 旧版逐字节切分实现的原样参照，用来证明新切分器在所有分隔符与字节切片下结果完全一致。
private func legacySSEEvents<S: Sequence>(bytes: S) -> [Data] where S.Element == UInt8 {
    var eventBuffer = Data()
    var lastBytes: [UInt8] = []
    var result: [Data] = []
    for byte in bytes {
        eventBuffer.append(byte)
        lastBytes.append(byte)
        if lastBytes.count > 4 {
            lastBytes.removeFirst(lastBytes.count - 4)
        }
        let hitLF = lastBytes.suffix(2).elementsEqual([0x0A, 0x0A])
        let hitCR = lastBytes.suffix(2).elementsEqual([0x0D, 0x0D])
        let hitCRLF = lastBytes.count >= 4 && lastBytes.suffix(4).elementsEqual([0x0D, 0x0A, 0x0D, 0x0A])
        if hitLF || hitCR || hitCRLF {
            let delimiterLength = hitCRLF ? 4 : 2
            let eventData = eventBuffer.dropLast(delimiterLength)
            eventBuffer.removeAll(keepingCapacity: true)
            lastBytes.removeAll(keepingCapacity: true)
            guard !eventData.isEmpty else { continue }
            result.append(Data(eventData))
        }
    }
    if !eventBuffer.isEmpty {
        result.append(eventBuffer)
    }
    return result
}

private final class SSEStubConfig: @unchecked Sendable {
    static let shared = SSEStubConfig()
    private let lock = NSLock()
    private var payload = Data()
    private var chunkSize = 7

    func configure(payload: Data, chunkSize: Int) {
        lock.lock()
        self.payload = payload
        self.chunkSize = chunkSize
        lock.unlock()
    }

    var snapshot: (Data, Int) {
        lock.lock()
        defer { lock.unlock() }
        return (payload, chunkSize)
    }
}

private final class UncompressedSSEStubProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "text/event-stream; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let (data, configuredStep) = SSEStubConfig.shared.snapshot
        let step = max(1, configuredStep)
        var offset = 0
        while offset < data.count {
            let end = min(offset + step, data.count)
            client?.urlProtocol(self, didLoad: data.subdata(in: offset..<end))
            offset = end
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("SSEEventFramer")
struct SSEEventFramerTests {
    @Test("混合分隔符与多字节字符在任意字节切分下与旧切分器结果完全一致")
    func framerMatchesLegacyAcrossArbitraryByteBoundaries() {
        let raw = """
        \n\ndata: {"a":1}\r\n\r\ndata: {"text":"你好🎉"}\r\rdata: [DONE]\n\n\n\n\r\n\n: keep-alive\n\ndata: 尾块无空行
        """
        let bytes = Array(raw.utf8)
        let expected = legacySSEEvents(bytes: bytes)

        for chunkSize in [1, 2, 3, 4, 5, 6, 7, 11, 16, 64, 1024] {
            var framer = SSEEventFramer()
            var collected: [Data] = []
            var index = 0
            while index < bytes.count {
                let end = min(index + chunkSize, bytes.count)
                for byte in bytes[index..<end] {
                    if let event = framer.process(byte: byte) {
                        collected.append(event)
                    }
                }
                index = end
            }
            if let tail = framer.flushTail() {
                collected.append(tail)
            }
            #expect(collected == expected, "chunkSize=\(chunkSize) 切分结果不一致")
        }

        // 纯换行边界连击也不得产生空事件或残留半帧。
        let onlyDelimiters = Array("\n\n\r\r\r\n\r\n\n\n".utf8)
        var framer = SSEEventFramer()
        var collected: [Data] = []
        for byte in onlyDelimiters {
            if let event = framer.process(byte: byte) { collected.append(event) }
        }
        if let tail = framer.flushTail() { collected.append(tail) }
        #expect(collected == legacySSEEvents(bytes: onlyDelimiters))
        #expect(collected.isEmpty)
    }

    @Test("跨多次缓冲压缩后 5 万条事件仍无丢失、无错位、无重复")
    func framerCompactionKeepsLargeStreamExact() {
        var framer = SSEEventFramer()
        var collected: [Data] = []
        for index in 0..<50_000 {
            for byte in "data: {\"i\":\(index)}\n\n".utf8 {
                if let event = framer.process(byte: byte) {
                    collected.append(event)
                }
            }
        }
        #expect(framer.flushTail() == nil)
        #expect(collected.count == 50_000)
        for index in stride(from: 0, to: 50_000, by: 499) {
            #expect(collected[index] == Data("data: {\"i\":\(index)}".utf8))
        }
        #expect(collected.last == Data("data: {\"i\":49999}".utf8))
    }

    @Test("emitSSEEvents 在混合分隔大流上保持早停与尾部回调契约")
    func emitSSEEventsPreservesEarlyStopAndTailContracts() async {
        let provider = NetworkProvider()
        let mixed = "data: 一\n\ndata: 二\r\n\r\ndata: 三\r\ndata: 四尾"
        let all = await SSEEventBox()
        let continued = await provider.emitSSEEvents(from: Data(mixed.utf8)) { data in
            all.append(String(data: data, encoding: .utf8) ?? "")
            return true
        }
        #expect(continued)
        #expect(all.values == ["data: 一", "data: 二", "data: 三\r\ndata: 四尾"])

        let stopped = await SSEEventBox()
        let result = await provider.emitSSEEvents(from: Data(mixed.utf8)) { data in
            stopped.append(String(data: data, encoding: .utf8) ?? "")
            return stopped.values.count < 2
        }
        #expect(!result)
        #expect(stopped.values == ["data: 一", "data: 二"])
    }

    @Test("真实 stream 未压缩路径跨网络块切分与早停不丢 SSE 事件")
    func uncompressedStreamSplitsAcrossNetworkChunksAndStopsEarly() async throws {
        SSEStubConfig.shared.configure(
            payload: Data((
                "data: {\"choices\":[{\"delta\":{\"content\":\"你\"}}]}\r\n\r\n"
                + "data: {\"choices\":[{\"delta\":{\"content\":\"好\"}}]}\n\n"
                + "data: [DONE]"
            ).utf8),
            chunkSize: 5
        )

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UncompressedSSEStubProtocol.self]
        let session = URLSession(configuration: configuration)
        let provider = NetworkProvider(session: session)
        let request = HTTPRequest(url: URL(string: "https://sse-framer.invalid/v1/stream")!)

        let box = SSEEventBox()
        try await provider.stream(
            request,
            onResponse: { _ in },
            onChunk: { data in
                box.append(String(data: data, encoding: .utf8) ?? "")
                return true
            }
        )
        #expect(box.values == [
            "data: {\"choices\":[{\"delta\":{\"content\":\"你\"}}]}",
            "data: {\"choices\":[{\"delta\":{\"content\":\"好\"}}]}",
            "data: [DONE]",
        ])

        let earlyBox = SSEEventBox()
        try await provider.stream(
            request,
            onResponse: { _ in },
            onChunk: { data in
                earlyBox.append(String(data: data, encoding: .utf8) ?? "")
                return false
            }
        )
        #expect(earlyBox.values == [
            "data: {\"choices\":[{\"delta\":{\"content\":\"你\"}}]}",
        ])
    }
}

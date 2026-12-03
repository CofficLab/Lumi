import Foundation
@testable import PluginProjectRAG
import ProjectRAGEngine
import Testing

@Suite("ProjectRAGIndexingPause")
@MainActor
struct ProjectRAGIndexingPauseTests {
    private func makeService() -> RAGService {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rag-pause-\(UUID().uuidString)", isDirectory: true)
        return RAGService(databaseDirectoryProvider: { directory })
    }

    @Test("Provider 把暂停状态转发给 RAGService")
    func providerForwardsPauseState() async {
        let service = makeService()
        let provider = ProjectRAGProvider(service: service, project: nil)

        #expect(await provider.isIndexingPaused() == false)

        await provider.setIndexingPaused(true)
        #expect(await provider.isIndexingPaused())
        #expect(await service.isIndexingPaused())

        await provider.setIndexingPaused(false)
        #expect(await provider.isIndexingPaused() == false)
        #expect(await service.isIndexingPaused() == false)
    }
}

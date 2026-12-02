import Foundation
import ProviderProjectRAG
import Testing
@testable import PluginProjects

@MainActor
private final class StubIndexingProvider: ProjectRAGProviding {
    var isInitialized = true
    var currentProjectPath: String? = nil
    private(set) var paused = false

    func search(query: String, projectPath: String?, topK: Int) async throws -> ProjectRAGResponse {
        ProjectRAGResponse(query: query, results: [])
    }

    func ensureIndexed(projectPath: String, force: Bool, background: Bool) async throws {}

    func indexStatus(projectPath: String) async throws -> ProjectRAGIndexStatus? { nil }

    func isIndexingPaused() async -> Bool { paused }

    func setIndexingPaused(_ paused: Bool) async { self.paused = paused }
}

@Suite("ProjectRAGIndexingCapability")
@MainActor
struct ProjectRAGIndexingCapabilityTests {
    @Test("能力把暂停状态转发给 Provider")
    func capabilityForwardsPauseState() async {
        let provider = StubIndexingProvider()
        let capability = ProjectRAGIndexingCapability { provider }

        #expect(capability.isAvailable)
        #expect(await capability.isPaused() == false)

        await capability.setPaused(true)
        #expect(provider.paused)
        #expect(await capability.isPaused())
    }

    @Test("Provider 缺失时能力不可用且不报错")
    func capabilityWithoutProvider() async {
        let capability = ProjectRAGIndexingCapability { nil }

        #expect(capability.isAvailable == false)
        #expect(await capability.isPaused() == false)
        await capability.setPaused(true)
    }

    @Test("ViewModel 读取并写回暂停状态")
    func viewModelReflectsPauseState() async {
        let provider = StubIndexingProvider()
        let viewModel = ProjectRAGIndexingViewModel(
            capability: ProjectRAGIndexingCapability { provider }
        )

        await viewModel.load()
        #expect(viewModel.isAvailable)
        #expect(viewModel.isPaused == false)

        await viewModel.setPaused(true)
        #expect(viewModel.isPaused)
        #expect(provider.paused)
    }
}

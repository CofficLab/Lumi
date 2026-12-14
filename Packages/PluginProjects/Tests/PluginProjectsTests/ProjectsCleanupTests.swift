import Foundation
import ProviderProject
import Testing
@testable import PluginProjects

/// 失效项目清理测试。
///
/// 「失效」只覆盖 `missingDirectory`：目录在磁盘上确实不存在。卷不可达
/// （U 盘被拔出、网络卷断开）是临时状态，设备接回来项目就恢复有效，
/// 清掉等于丢用户数据。
///
/// - Note: 套件标记为 `.serialized`，因为用例会替换全局的存储探测器。
@MainActor
@Suite("失效项目清理", .serialized)
struct ProjectsCleanupTests {

    // MARK: - Fixtures

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ProjectsCleanup-\(UUID().uuidString)")
    }

    private func makeViewModel(paths: [String]) -> (ProjectsViewModel, DefaultProjectProvider) {
        let provider = DefaultProjectProvider()
        provider.synchronizeProjects(
            paths.map { ProjectInfo(name: URL(fileURLWithPath: $0).lastPathComponent, path: $0) }
        )
        let viewModel = ProjectsViewModel(
            store: ProjectsStore(pluginDirectory: temporaryDirectory()),
            projectCapability: ProjectsProjectCapabilityAdapter(project: provider)
        )
        viewModel.syncFromProvider(persist: false)
        return (viewModel, provider)
    }

    /// 替换存储探测器并清空缓存，测试结束后恢复。
    private func withProbe(
        _ probe: @escaping (String) -> StorageProbeResult,
        _ body: () -> Void
    ) {
        let original = ProjectStorageDetector.probe
        ProjectStorageDetector.probe = probe
        ProjectStorageDetector.invalidateAll()
        defer {
            ProjectStorageDetector.probe = original
            ProjectStorageDetector.invalidateAll()
        }
        body()
    }

    /// 把所有路径的探测结果写入缓存（视图读取的是缓存，不做同步 I/O）。
    private func cacheKinds(for paths: [String]) {
        for path in paths {
            _ = ProjectStorageDetector.probeAndCache(for: path)
        }
    }

    /// 清理后的项目切换在 `Task` 中执行，这里等它落地。
    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 {
            if condition() { return }
            await Task.yield()
        }
    }

    private static func internalDiskProbe(_ path: String) -> StorageProbeResult {
        path.contains("gone")
            ? .missingDirectory
            : .traits(VolumeTraits(isLocal: true, isInternal: true))
    }

    // MARK: - Tests

    /// 卷不可达与目录缺失都算「不可用」，但只有后者可以清理。
    @Test("只有目录缺失才算可清理")
    func onlyMissingDirectoryIsCleanable() {
        #expect(ProjectStorageKind.missingDirectory.isCleanable)
        #expect(!ProjectStorageKind.unreachableVolume.isCleanable)
        #expect(!ProjectStorageKind.internalDisk.isCleanable)
        #expect(!ProjectStorageKind.externalDisk.isCleanable)
        #expect(!ProjectStorageKind.networkVolume.isCleanable)
    }

    @Test("清理只移除目录缺失的项目")
    func removesOnlyMissingProjects() {
        let (viewModel, provider) = makeViewModel(paths: ["/tmp/clean-a", "/tmp/gone-b", "/tmp/clean-c"])
        withProbe(Self.internalDiskProbe) {
            cacheKinds(for: provider.projects.map(\.path))

            #expect(viewModel.missingProjects.map(\.path) == ["/tmp/gone-b"])
            #expect(viewModel.removeMissingProjects() == 1)
        }

        #expect(provider.projects.map(\.path) == ["/tmp/clean-a", "/tmp/clean-c"])

        // 清理后入口必须自行消失，而不是仍显示「1 个失效项目」。
        viewModel.syncFromProvider(persist: false)
        #expect(viewModel.missingProjects.isEmpty)
    }

    /// 外置盘被拔出时读不到卷属性，目录本身没被删除，不能当成失效清理。
    @Test("卷不可达的项目不会被清理")
    func keepsUnreachableVolumeProjects() {
        let (viewModel, provider) = makeViewModel(paths: ["/Volumes/USB/project"])
        withProbe({ _ in .unreachableVolume }) {
            cacheKinds(for: provider.projects.map(\.path))

            #expect(viewModel.missingProjects.isEmpty)
            #expect(viewModel.removeMissingProjects() == 0)
        }
        #expect(provider.projects.count == 1)
    }

    @Test("当前项目被清理时切换到剩余第一个项目")
    func switchesCurrentProjectAfterCleanup() async throws {
        let (viewModel, provider) = makeViewModel(paths: ["/tmp/gone", "/tmp/alive"])
        try await provider.openProject(at: "/tmp/gone")
        viewModel.syncFromProvider(persist: false)
        #expect(viewModel.currentProject?.path == "/tmp/gone")

        withProbe(Self.internalDiskProbe) {
            cacheKinds(for: provider.projects.map(\.path))
            #expect(viewModel.removeMissingProjects() == 1)
        }

        await waitUntil { provider.currentProject?.path == "/tmp/alive" }
        #expect(provider.currentProject?.path == "/tmp/alive")
        #expect(provider.projects.map(\.path) == ["/tmp/alive"])
    }

    @Test("失效项目被清空后关闭当前项目")
    func closesProjectWhenEverythingIsMissing() async throws {
        let (viewModel, provider) = makeViewModel(paths: ["/tmp/only-gone"])
        try await provider.openProject(at: "/tmp/only-gone")
        viewModel.syncFromProvider(persist: false)
        #expect(viewModel.currentProject?.path == "/tmp/only-gone")

        withProbe({ _ in .missingDirectory }) {
            cacheKinds(for: provider.projects.map(\.path))
            #expect(viewModel.removeMissingProjects() == 1)
        }

        await waitUntil { provider.currentProject == nil }
        #expect(provider.projects.isEmpty)
        #expect(provider.currentProject == nil)
    }

    @Test("没有失效项目时清理不动列表")
    func noopWhenNothingIsMissing() {
        let (viewModel, provider) = makeViewModel(paths: ["/tmp/a", "/tmp/b"])
        withProbe({ _ in .traits(VolumeTraits(isLocal: true, isInternal: true)) }) {
            cacheKinds(for: provider.projects.map(\.path))

            #expect(viewModel.missingProjects.isEmpty)
            #expect(viewModel.removeMissingProjects() == 0)
        }
        #expect(provider.projects.count == 2)
    }
}
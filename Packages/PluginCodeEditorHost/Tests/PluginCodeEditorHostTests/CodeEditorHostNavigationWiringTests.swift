import EditorService
import KernelCore
import ProviderEditor
import Testing
@testable import EditorService
@testable import PluginCodeEditorHost

@MainActor
struct CodeEditorHostNavigationWiringTests {
    @Test("boot wires LSP coordinator, jump delegate, external opener and navigation context menu")
    func bootWiresNavigationCapabilities() throws {
        let kernel = KernelCoreContainer()
        let plugin = CodeEditorHostPlugin()
        try kernel.start(plugins: [plugin])

        let service = try #require(plugin.editorServiceForTesting)
        let coordinator = try #require(plugin.lspCoordinatorForTesting)
        let state = service.state

        #expect(state.lspClient as AnyObject === coordinator)
        #expect(state.jumpDelegate != nil)
        #expect(state.jumpDelegate?.lspClient as AnyObject? === coordinator)
        #expect(state.jumpDelegate?.lspClientProvider?() as AnyObject? === coordinator)
        #expect(state.jumpDelegate?.onLocationJump != nil)
        #expect(state.jumpDelegate?.onNavigationShortcut != nil)
        #expect(state.openExternalFileHandler != nil)
        #expect(state.internalLocationFileOpener != nil)

        state.completeFileLoadForTesting(
            url: URL(fileURLWithPath: "/tmp/HostWiringTest.swift"),
            text: "let alpha = 1\n"
        )
        let invocation = state.editorCommandInvocationContext(for: nil)
        let menuIDs = Set(state.editorContextMenuPresentationModel(for: invocation, matching: "", categories: nil).flattenedCommands.map(\.id))
        #expect(menuIDs.contains("builtin.go-to-definition"))
        #expect(menuIDs.contains("builtin.go-to-declaration"))
        #expect(menuIDs.contains("builtin.go-to-type-definition"))
        #expect(menuIDs.contains("builtin.go-to-implementation"))

        try kernel.stop()
        #expect(plugin.lspCoordinatorForTesting == nil)
        #expect(plugin.editorServiceForTesting == nil)
        #expect(state.openExternalFileHandler == nil)
    }
}

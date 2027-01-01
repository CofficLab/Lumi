import EditorService
import EditorSource
import LumiUI
import ProviderEditor
import SwiftUI

/// Host-owned standard source editor surface.
///
/// Workspace shells consume this view through `EditorSurfaceProviding`, keeping
/// concrete `EditorService` and `EditorSource` types behind the host boundary.
struct EditorSurfaceView: View {
    @ObservedObject var state: EditorState
    @ObservedObject private var fileSurfaceRegistry: EditorFileSurfaceRegistry

    private let adapter = SourceEditorAdapter()

    @State private var textCoordinator: EditorCoordinator?
    @State private var cursorCoordinator: CursorCoordinator?
    @State private var scrollCoordinator: ScrollCoordinator?
    @State private var contextMenuCoordinator: ContextMenuCoordinator?

    init(state: EditorState, fileSurfaceRegistry: EditorFileSurfaceRegistry = .shared) {
        _state = ObservedObject(wrappedValue: state)
        _fileSurfaceRegistry = ObservedObject(wrappedValue: fileSurfaceRegistry)
    }

    var body: some View {
        Group {
            if let currentFileURL = state.currentFileURL,
               let surfaceProvider = fileSurfaceRegistry.provider(for: currentFileURL) {
                surfaceProvider.makeView(for: currentFileURL)
                    .id(currentFileURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let content = state.content,
               textCoordinator != nil,
               cursorCoordinator != nil,
               scrollCoordinator != nil,
               contextMenuCoordinator != nil {
                SourceEditor(
                    content,
                    language: adapter.resolvedLanguage(for: state),
                    configuration: adapter.configuration(
                        for: state,
                        completionTriggerCharacters: state.lspClient.completionTriggerCharacters()
                    ),
                    state: sourceEditorBinding,
                    coordinators: activeCoordinators,
                    jumpToDefinitionDelegate: state.jumpDelegate
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.isFileLoadInProgress {
                ProgressView(CodeEditorHostLocalization.string("Opening file…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AppEmptyState(
                    icon: "doc.text",
                    title: CodeEditorHostLocalization.string("No file open"),
                    description: CodeEditorHostLocalization.string("Select a file from the Explorer to begin editing.")
                )
            }
        }
        .onAppear(perform: initializeCoordinators)
    }

    private func initializeCoordinators() {
        if textCoordinator == nil {
            textCoordinator = EditorCoordinator(state: state)
        }
        textCoordinator?.jumpDelegate = state.jumpDelegate
        if cursorCoordinator == nil { cursorCoordinator = CursorCoordinator(state: state) }
        if scrollCoordinator == nil { scrollCoordinator = ScrollCoordinator(state: state) }
        if contextMenuCoordinator == nil { contextMenuCoordinator = ContextMenuCoordinator(state: state) }
    }

    private var activeCoordinators: [TextViewCoordinator] {
        adapter.activeCoordinators(
            textCoordinator: textCoordinator,
            cursorCoordinator: cursorCoordinator,
            scrollCoordinator: scrollCoordinator,
            contextMenuCoordinator: contextMenuCoordinator,
            hoverCoordinator: nil
        )
    }

    private var sourceEditorBinding: Binding<SourceEditorState> {
        Binding(
            get: {
                var editorState = state.editorState
                editorState.scrollPosition = nil
                return editorState
            },
            set: { newState in
                let update = EditorSourceEditorBindingController.update(
                    from: newState,
                    multiCursorSelectionCount: state.multiCursorState.all.count,
                    currentFindReplaceState: state.activeSession.findReplaceState
                )
                DispatchQueue.main.async {
                    state.applySourceEditorBindingUpdate(update)
                }
            }
        )
    }
}

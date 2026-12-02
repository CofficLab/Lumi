import LumiUI
import SwiftUI

/// 设置-项目页顶部的后台索引开关。
///
/// 语义是全局的：暂停后所有项目都不再自动建立或更新向量索引，
/// 实时检索工具（grep / search_code）不受影响。
@MainActor
struct ProjectRAGIndexingSection: View {
    @ObservedObject private var viewModel: ProjectRAGIndexingViewModel

    init(viewModel: ProjectRAGIndexingViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        AppSettingSection(
            title: pluginLocalization.string("Background Indexing"),
            footer: pluginLocalization.string("This setting applies to all projects."),
            titleAlignment: .leading
        ) {
            AppSettingToggleRow(
                pluginLocalization.string("Pause Background Indexing"),
                description: pluginLocalization.string("Pausing stops automatic index building and updates. Code search still works."),
                icon: "pause.circle",
                isOn: Binding(
                    get: { viewModel.isPaused },
                    set: { newValue in
                        Task { await viewModel.setPaused(newValue) }
                    }
                )
            )
        }
    }
}

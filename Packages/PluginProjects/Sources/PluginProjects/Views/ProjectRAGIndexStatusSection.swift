import LumiUI
import SwiftUI

/// 设置-项目页的项目 RAG 索引状态区块。
///
/// 展示单个项目的索引详情：状态、最后索引时间、文件数、块数等。
@MainActor
struct ProjectRAGIndexStatusSection: View {
    @StateObject private var viewModel: ProjectRAGIndexStatusViewModel
    @LumiTheme private var theme

    private let projectPath: String

    init(projectPath: String, capability: ProjectRAGIndexingCapability) {
        self.projectPath = projectPath
        self._viewModel = StateObject(
            wrappedValue: ProjectRAGIndexStatusViewModel(
                projectPath: projectPath,
                capability: capability
            )
        )
    }

    var body: some View {
        AppSettingSection(
            title: pluginLocalization.string("RAG Index"),
            titleAlignment: .leading
        ) {
            VStack(spacing: 0) {
                // 索引状态行
                statusRow

                Divider().padding(.vertical, 8)

                // 最后索引时间
                if let status = viewModel.indexStatus {
                    detailRow(
                        title: pluginLocalization.string("Last Indexed"),
                        icon: "clock",
                        value: formattedDate(status.lastIndexedAt)
                    )

                    Divider().padding(.vertical, 8)

                    // 文件数
                    detailRow(
                        title: pluginLocalization.string("Indexed Files"),
                        icon: "doc",
                        value: formattedNumber(status.fileCount)
                    )

                    Divider().padding(.vertical, 8)

                    // 代码块数
                    detailRow(
                        title: pluginLocalization.string("Code Chunks"),
                        icon: "curlybraces",
                        value: formattedNumber(status.chunkCount)
                    )

                    if viewModel.displayStatus == .stale {
                        Divider().padding(.vertical, 8)

                        // 重建索引按钮
                        rebuildButton
                    }
                } else if viewModel.displayStatus == .notIndexed {
                    // 未索引时显示重建按钮
                    rebuildButton
                }
            }
        }
        .task {
            await viewModel.load()
        }
        .onAppear {
            viewModel.refresh()
        }
    }

    // MARK: - Subviews

    private var statusRow: some View {
        HStack(spacing: 10) {
            Image(systemName: viewModel.displayStatus.icon)
                .foregroundStyle(statusColor)
                .font(.system(size: 14))

            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle)
                    .font(.callout)
                    .foregroundStyle(theme.textPrimary)

                if viewModel.displayStatus == .indexing {
                    Text(pluginLocalization.string("Indexing in progress..."))
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary)
                }
            }

            Spacer()

            if viewModel.displayStatus == .indexing {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    private var rebuildButton: some View {
        HStack {
            Spacer()
            AppButton(
                pluginLocalization.string("Rebuild Index"),
                systemImage: "arrow.clockwise",
                style: .secondary,
                size: .small
            ) {
                Task {
                    await viewModel.rebuildIndex()
                }
            }
            .disabled(viewModel.displayStatus == .indexing)
        }
        .padding(.vertical, 4)
    }

    private func detailRow(title: String, icon: String, value: String) -> some View {
        AppSettingRow(title: title, icon: icon) {
            Text(value)
                .font(.callout)
                .foregroundStyle(theme.textSecondary)
        }
    }

    // MARK: - Helpers

    private var statusTitle: String {
        switch viewModel.displayStatus {
        case .indexed:
            return pluginLocalization.string("Indexed")
        case .indexing:
            return pluginLocalization.string("Indexing")
        case .stale:
            return pluginLocalization.string("Index Outdated")
        case .notIndexed:
            return pluginLocalization.string("Not Indexed")
        }
    }

    private var statusColor: Color {
        switch viewModel.displayStatus {
        case .indexed: return .green
        case .indexing: return .blue
        case .stale: return .orange
        case .notIndexed: return .secondary
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private func formattedNumber(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }
}

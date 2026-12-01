import ProviderToolManager
import SwiftUI

/// ChatToolbar 上的子代理运行指示器：胶囊按钮 + 弹层。
///
/// 视觉风格对齐 `GitChatToolbarButton`：图标 + 计数徽标，颜色随注意力状态
/// 变化——运行中为强调色，有子代理等待用户为橙色，有失败为红色（#1328 Task 8）。
struct SubagentActivityToolbarButton: View {
    @ObservedObject var viewModel: SubagentActivityViewModel
    @State private var isPopoverPresented = false

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            label
        }
        .buttonStyle(.plain)
        .help(pluginLocalization.string("Subagents"))
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            SubagentActivityPopoverView(viewModel: viewModel)
        }
        .onChange(of: viewModel.selectedConversationID) { newValue in
            // 会话切换：关闭弹层避免显示旧会话的子代理状态。
            if newValue == nil {
                isPopoverPresented = false
            }
        }
    }

    // MARK: - Label

    private var label: some View {
        HStack(spacing: 3) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 10, weight: .medium))

            Text("\(viewModel.activeCount)")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .foregroundColor(toneColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            toneColor.opacity(0.22),
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
    }

    private var toneColor: Color {
        switch viewModel.indicatorTone {
        case .failure: return .red
        case .waiting: return .orange
        case .running, .idle: return .accentColor
        }
    }
}

/// ChatToolbar 弹层：当前会话的子代理委托列表。
///
/// 顺序按注意力排：等待用户与失败在前，运行中其次，最近结束的收尾（#1328 Task 8）。
struct SubagentActivityPopoverView: View {
    @ObservedObject var viewModel: SubagentActivityViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(pluginLocalization.string("Subagents"))
                        .font(.headline)
                    Spacer()
                    Text("\(viewModel.activeCount)")
                        .foregroundStyle(.secondary)
                        .font(.subheadline.monospacedDigit())
                }

                if viewModel.jobs.isEmpty {
                    emptyState
                } else {
                    if !viewModel.attentionSubagents.isEmpty {
                        section(
                            title: pluginLocalization.string("Needs attention"),
                            tint: .orange
                        ) {
                            ForEach(viewModel.attentionSubagents) { job in
                                SubagentActivityRow(job: job, viewModel: viewModel)
                            }
                        }
                    }

                    if !viewModel.runningSubagents.isEmpty {
                        section(
                            title: pluginLocalization.string("Running"),
                            tint: .accentColor
                        ) {
                            ForEach(viewModel.runningSubagents) { job in
                                SubagentActivityRow(job: job, viewModel: viewModel)
                            }
                        }
                    }

                    if !viewModel.recentlyFinishedSubagents.isEmpty {
                        section(
                            title: pluginLocalization.string("Finished"),
                            tint: .secondary
                        ) {
                            ForEach(viewModel.recentlyFinishedSubagents) { job in
                                SubagentActivityRow(job: job, viewModel: viewModel)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 360)
        .frame(minHeight: 160, maxHeight: 420)
        .background(.background)
        .onAppear { viewModel.refresh() }
    }

    private var emptyState: some View {
        Text(pluginLocalization.string("No subagents in this conversation"))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 80)
    }

    private func section<Content: View>(
        title: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .textCase(.uppercase)
            VStack(spacing: 1) {
                content()
            }
        }
    }
}

private struct SubagentActivityRow: View {
    let job: ToolJob
    @ObservedObject var viewModel: SubagentActivityViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            statusIcon
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(viewModel.rowTitle(for: job))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                statusLine
                if let tool = viewModel.currentTool(for: job) {
                    currentToolLine(tool)
                }
                metricsLine
                if let progress = job.latestProgress?.message, !progress.isEmpty, !job.status.isTerminal {
                    Text(progress)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    private var statusLine: some View {
        HStack(spacing: 5) {
            Text(viewModel.statusTitle(for: job))
            if let duration = viewModel.elapsedDuration(for: job) {
                Text("·")
                Text(viewModel.formatDuration(duration))
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func currentToolLine(_ tool: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 9, weight: .medium))
            Text(tool)
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .help(pluginLocalization.string("Current tool"))
    }

    private var metricsLine: some View {
        HStack(spacing: 10) {
            metric(
                icon: "hammer",
                value: viewModel.completedToolCount(for: job),
                help: pluginLocalization.string("Tool calls")
            )

            let pending = viewModel.pendingMessageCount(for: job)
            if pending > 0 {
                metric(
                    icon: "envelope.badge",
                    value: pending,
                    help: pluginLocalization.string("Pending messages")
                )
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func metric(icon: String, value: Int, help: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .medium))
            Text("\(value)")
        }
        .help(help)
    }

    @ViewBuilder
    private var statusIcon: some View {
        if job.status == .running || job.status == .queued {
            ProgressView()
                .controlSize(.mini)
        } else {
            Image(systemName: iconName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(iconColor)
        }
    }

    private var iconName: String {
        if viewModel.isFailed(job) { return "exclamationmark.triangle.fill" }
        switch job.status {
        case .waitingForUser: return "hand.raised.fill"
        case .completed: return "checkmark.circle.fill"
        case .cancelled, .cancelling: return "xmark.circle.fill"
        case .queued, .running, .failed, .timedOut: return "circle"
        }
    }

    private var iconColor: Color {
        if viewModel.isFailed(job) { return .red }
        switch job.status {
        case .waitingForUser: return .orange
        case .completed: return .green
        case .cancelled, .cancelling: return .secondary
        case .queued, .running, .failed, .timedOut: return .accentColor
        }
    }
}

import LumiUI
import SwiftUI
import KernelCore

public struct NetworkHistoryDetailView: View {
    @ObservedObject private var historyViewModel: NetworkHistoryViewModel
    @ObservedObject private var viewModel: NetworkManagerViewModel
    @LumiTheme private var theme

    init(viewModel: NetworkManagerViewModel, historyViewModel: NetworkHistoryViewModel) {
        self.viewModel = viewModel
        self.historyViewModel = historyViewModel
    }

    init() { self.init(viewModel: NetworkManagerViewModel(), historyViewModel: NetworkHistoryViewModel()) }
    @State private var selectedRange: TimeRange = .hour1

    private var selectedRangeIndex: Binding<Int> {
        Binding(
            get: { TimeRange.allCases.firstIndex(of: selectedRange) ?? 0 },
            set: { index in
                guard TimeRange.allCases.indices.contains(index) else { return }
                selectedRange = TimeRange.allCases[index]
            }
        )
    }

    public var body: some View {
        // 与 CPU / 内存详情弹层一致：HoverableContainerView 已给 12pt 外边距，内部不再叠加水平边距。
        VStack(alignment: .leading, spacing: 12) {
            MonitorDetailHeader(
                title: pluginLocalization.string("History Trend"),
                options: TimeRange.allCases.map(\.localizedName),
                selection: selectedRangeIndex
            )

            MonitorCard(height: MonitorLayout.graphHeight) {
                NetworkHistoryGraphView(
                    dataPoints: historyViewModel.data(for: selectedRange),
                    timeRange: selectedRange
                )
            }

            HStack {
                AppSectionLabel(pluginLocalization.string("Process Monitor"))

                Spacer(minLength: 8)

                Text("\(viewModel.filteredProcesses.count)")
                    .font(.appMonoCaption)
                    .foregroundStyle(theme.textSecondary)
            }

            MonitorProcessListCard(
                isEmpty: viewModel.filteredProcesses.isEmpty,
                emptyText: pluginLocalization.string(viewModel.hasProcessSnapshot ? "No active processes" : "Collecting...")
            ) {
                ForEach(viewModel.filteredProcesses) { process in
                    NetworkProcessMetricRow(process: process, maxSpeed: maxProcessSpeed)
                }
            }
        }
        // 详情 popover 独立窗口，onAppear/onDisappear 与生命周期一致；与主弹窗的窗口可见性计数互不干扰。
        .onAppear { viewModel.acquireProcessMonitor() }
        .onDisappear { viewModel.releaseProcessMonitor() }
    }

    private var maxProcessSpeed: Double {
        viewModel.filteredProcesses.first?.totalSpeed ?? 0
    }
}

#Preview("Network Status Bar Popup") {
    NetworkMenuBarPopupView()
        .frame(width: 280)
}

#Preview("Network History Detail") {
    NetworkHistoryDetailView()
        .padding(12)
        .frame(width: 600)
}

import LumiUI
import SwiftUI
import KernelCore

/// Menu bar popup view for Network Manager plugin
public struct NetworkMenuBarPopupView: View {
    // MARK: - Properties

    @ObservedObject private var viewModel: NetworkManagerViewModel
    @ObservedObject private var historyViewModel: NetworkHistoryViewModel
    @LumiTheme private var theme

    init(viewModel: NetworkManagerViewModel, historyViewModel: NetworkHistoryViewModel) {
        self.viewModel = viewModel
        self.historyViewModel = historyViewModel
    }

    init() { self.init(viewModel: NetworkManagerViewModel(), historyViewModel: NetworkHistoryViewModel()) }

    // MARK: - Body

    public var body: some View {
        // 显式稳定 id，避免 1Hz 刷新重建视图时 HoverableContainerView 默认 UUID 变化导致弹层残留。
        // 区块之间的分隔线由宿主统一绘制，行内不再重复插 Divider（与 CPU / 内存一致）。
        HoverableContainerView(
            detailView: NetworkHistoryDetailView(viewModel: viewModel, historyViewModel: historyViewModel),
            id: "lumi.network.popup"
        ) {
            VStack(spacing: 0) {
                liveSpeedView

                TopNetworkProcessesView(viewModel: viewModel)
            }
        }
    }

    // MARK: - Live Speed View

    private var liveSpeedView: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonitorSectionHeader(
                title: pluginLocalization.string("Network Speed"),
                systemImage: "network"
            )

            HStack(spacing: 12) {
                speedItem(
                    systemImage: "arrow.down.circle.fill",
                    iconColor: .green,
                    text: SpeedFormatter.formatForStatusBar(viewModel.networkState.downloadSpeed)
                )

                speedItem(
                    systemImage: "arrow.up.circle.fill",
                    iconColor: .red,
                    text: SpeedFormatter.formatForStatusBar(viewModel.networkState.uploadSpeed)
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func speedItem(systemImage: String, iconColor: Color, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.appCaptionEmphasized)
                .foregroundStyle(iconColor)
                .frame(width: 16, alignment: .center)

            Text(text)
                .font(.appBodyEmphasized)
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Preview

#Preview("Network Status Bar Popup") {
    NetworkMenuBarPopupView()
        .frame(width: 280)
}

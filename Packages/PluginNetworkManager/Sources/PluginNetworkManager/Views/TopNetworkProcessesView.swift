import AppKit
import LumiUI
import SwiftUI
import KernelCore

/// 主菜单栏弹窗网络区块内联展示的高占用网络进程。
///
/// 行样式与 CPU / 内存区块的进程行完全一致：16pt 图标、`.appBody` 名称、
/// 68pt 数值列和 40×4 迷你进度条。数值为当前采样周期内的下载 + 上传速率，
/// 不是累计字节；进度条以榜首进程速率为满格。
public struct TopNetworkProcessesView: View {
    // MARK: - Properties

    @ObservedObject private var viewModel: NetworkManagerViewModel
    @LumiTheme private var theme

    public init(viewModel: NetworkManagerViewModel) {
        self.viewModel = viewModel
    }

    // MARK: - Body

    public var body: some View {
        let processes = viewModel.topNetworkProcesses
        let maxSpeed = processes.map(\.totalSpeed).max() ?? 0

        VStack(alignment: .leading, spacing: 0) {
            if processes.isEmpty {
                Text(pluginLocalization.string(viewModel.hasProcessSnapshot ? "No active processes" : "Collecting..."))
                    .font(.appCaption)
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 2) {
                    ForEach(processes) { process in
                        NetworkProcessMetricRow(process: process, maxSpeed: maxSpeed)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .background(theme.textSecondary.opacity(0.06))
        .background(
            // 菜单栏主弹窗的 NSPopover 会被复用，onAppear/onDisappear 不能可靠
            // 反映弹窗开关；改为监听视图所在窗口的可见性来启停 nettop。
            WindowVisibilityObserver { isVisible in
                if isVisible {
                    viewModel.acquireProcessMonitor()
                } else {
                    viewModel.releaseProcessMonitor()
                }
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        )
    }
}

/// 单条网络进程记录：与 Device 的 `ProcessMetricRow` 共用同一套行几何与 LumiUI 字体令牌。
/// 主弹窗 Top 5 与悬停详情完整列表复用此视图，保证两处行样式一致。
struct NetworkProcessMetricRow: View {
    @LumiTheme private var theme

    let process: NetworkProcess
    let maxSpeed: Double

    var body: some View {
        HStack(spacing: 8) {
            iconForProcess
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 16, height: 16)

            HStack(spacing: 4) {
                Text(process.name)
                    .font(.appBody)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)

                if process.instanceCount > 1 {
                    Text("×\(process.instanceCount)")
                        .font(.appMonoMicro)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize()
                }

                if process.isCurrentApp {
                    Text(pluginLocalization.string("This app"))
                        .font(.appMicro)
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.textSecondary.opacity(0.12)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(SpeedFormatter.formatForStatusBar(process.totalSpeed))
                .font(.appMonoCaption)
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .frame(width: MonitorLayout.processValueWidth, alignment: .trailing)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.textSecondary.opacity(0.15))

                    Capsule()
                        .fill(theme.primary.opacity(0.8))
                        .frame(width: geometry.size.width * barFraction)
                }
            }
            .frame(width: MonitorLayout.processBarWidth, height: 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
    }

    private var iconForProcess: Image {
        if let icon = process.icon {
            return Image(nsImage: icon)
        }
        return Image(systemName: "gearshape")
    }

    private var barFraction: CGFloat {
        guard maxSpeed > 0 else { return 0 }
        return CGFloat(min(max(process.totalSpeed / maxSpeed, 0), 1))
    }
}

// MARK: - 窗口可见性

/// 观察 SwiftUI 视图所在 NSWindow 的可见性。
///
/// 菜单栏主弹窗复用一个 `NSPopover` 与其 `NSHostingController`，视图不会随
/// 弹窗关闭而销毁，因此 `onAppear/onDisappear` 无法用来启停 nettop。
private struct WindowVisibilityObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> WindowVisibilityTrackingView {
        let view = WindowVisibilityTrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: WindowVisibilityTrackingView, context: Context) {
        nsView.onChange = onChange
    }
}

private final class WindowVisibilityTrackingView: NSView {
    var onChange: ((Bool) -> Void)?

    private weak var trackedWindow: NSWindow?
    private var timer: Timer?
    private var lastValue: Bool?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard let window else {
            timer?.invalidate()
            timer = nil
            trackedWindow = nil
            evaluateVisibility()
            return
        }

        trackedWindow = window
        lastValue = nil
        startTimer()
        evaluateVisibility()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(
            timeInterval: 0.75,
            target: self,
            selector: #selector(handleTick),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func handleTick() {
        evaluateVisibility()
    }

    private func evaluateVisibility() {
        let isVisible = trackedWindow?.isVisible ?? false
        guard lastValue != isVisible else { return }
        lastValue = isVisible
        onChange?(isVisible)
    }
}

// MARK: - 预览

#Preview("Top Network Processes") {
    TopNetworkProcessesView(viewModel: NetworkManagerViewModel())
        .frame(width: 280)
}

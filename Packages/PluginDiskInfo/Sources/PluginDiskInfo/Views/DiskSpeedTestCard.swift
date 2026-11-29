import LumiUI
import SwiftUI

/// Blackmagic 风格的顺序读写测速卡片。
struct DiskSpeedTestCard: View {
    @LumiTheme private var theme
    @ObservedObject var viewModel: DiskSpeedTestViewModel

    var body: some View {
        AppSettingSection(title: nil) {
            VStack(alignment: .leading, spacing: 18) {
                header
                controls

                if viewModel.isRunning {
                    progressBlock
                }

                if let message = viewModel.cancellationMessage {
                    AppStatusBanner(
                        kind: .info,
                        title: DiskInfoLocalization.string("Speed test cancelled"),
                        message: message
                    )
                }

                if let message = viewModel.errorMessage {
                    AppStatusBanner(
                        kind: .error,
                        title: DiskInfoLocalization.string("Speed test failed"),
                        message: message
                    )
                }

                gaugeRow

                if let result = viewModel.result {
                    capabilityBlock(result)
                    detailsBlock(result)
                }

                footnote
            }
        }
    }

    // MARK: - Header & controls

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "speedometer")
                .foregroundStyle(theme.primary)
            Text(DiskInfoLocalization.string("Sequential read & write"))
                .font(.appBodyEmphasized)
                .foregroundStyle(theme.textPrimary)
            Spacer()
            AppTag(
                statusText,
                systemImage: viewModel.isRunning ? "waveform" : "checkmark.circle",
                style: viewModel.isRunning ? .accent : .subtle
            )
        }
    }

    private var statusText: String {
        if viewModel.isRunning { return DiskInfoLocalization.string("Running") }
        if viewModel.result != nil { return DiskInfoLocalization.string("Done") }
        return DiskInfoLocalization.string("Ready")
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Text(DiskInfoLocalization.string("Test location"))
                .font(.appCaption)
                .foregroundStyle(theme.textSecondary)

            Picker("", selection: $viewModel.selectedTargetID) {
                ForEach(viewModel.targets) { target in
                    Text(target.name).tag(Optional(target.id))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(viewModel.isRunning || viewModel.targets.isEmpty)
            .frame(maxWidth: 280)

            Spacer(minLength: 8)

            if viewModel.isRunning {
                AppButton(
                    DiskInfoLocalization.string("Stop"),
                    systemImage: "stop.fill",
                    style: .destructive,
                    size: .small
                ) {
                    viewModel.cancel()
                }
            } else {
                AppButton(
                    DiskInfoLocalization.string("Run Test"),
                    systemImage: "play.fill",
                    style: .primary,
                    size: .small
                ) {
                    viewModel.start()
                }
                .disabled(viewModel.selectedTarget == nil)
            }
        }
    }

    private var progressBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(phaseText)
                    .font(.appCaption)
                    .foregroundStyle(theme.textSecondary)
                if viewModel.passNumber > 0 {
                    Text(String(format: DiskInfoLocalization.string("Pass %lld"), viewModel.passNumber))
                        .font(.appMonoCaption)
                        .foregroundStyle(theme.textTertiary)
                }
                Spacer()
                Text(DiskFormat.percent(viewModel.progress))
                    .font(.appMonoCaption)
                    .foregroundStyle(theme.primary)
            }

            ProgressView(value: viewModel.progress)
                .tint(theme.primary)
        }
    }

    private var phaseText: String {
        switch viewModel.phase {
        case .idle: return DiskInfoLocalization.string("Ready")
        case .preparing: return DiskInfoLocalization.string("Preparing")
        case .writing: return DiskInfoLocalization.string("Writing")
        case .reading: return DiskInfoLocalization.string("Reading")
        case .finished: return DiskInfoLocalization.string("Done")
        }
    }

    // MARK: - Gauges

    private var gaugeRow: some View {
        HStack(spacing: 16) {
            SpeedGaugeView(
                title: DiskInfoLocalization.string("Write"),
                bytesPerSecond: viewModel.liveWriteBytesPerSecond,
                scale: gaugeScale,
                color: theme.warning
            )
            SpeedGaugeView(
                title: DiskInfoLocalization.string("Read"),
                bytesPerSecond: viewModel.liveReadBytesPerSecond,
                scale: gaugeScale,
                color: theme.success
            )
        }
        .frame(maxWidth: .infinity)
    }

    private var gaugeScale: Double {
        DiskSpeedScale.niceMax(for: max(viewModel.liveWriteBytesPerSecond, viewModel.liveReadBytesPerSecond))
    }

    // MARK: - Will it work?

    private func capabilityBlock(_ result: DiskSpeedResult) -> some View {
        let writeSpeed = result.writeBytesPerSecond

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal")
                    .foregroundStyle(theme.primary)
                Text(DiskInfoLocalization.string("Will it work?"))
                    .font(.appBodyEmphasized)
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                Text(DiskFormat.speed(writeSpeed))
                    .font(.appMonoCaption)
                    .foregroundStyle(theme.textTertiary)
            }

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(DiskSpeedWorkload.commonProRes) { workload in
                    let supported = workload.isSupported(byWriteBytesPerSecond: writeSpeed)
                    HStack(spacing: 8) {
                        Image(systemName: supported ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(supported ? theme.success : theme.textTertiary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(workload.name)
                                .font(.appCaption)
                                .foregroundStyle(theme.textPrimary)
                            Text(String(format: "≥ %.1f MB/s", workload.megabytesPerSecond))
                                .font(.appMonoCaption)
                                .foregroundStyle(theme.textTertiary)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            Text(DiskInfoLocalization.string("Estimated from measured write speed and common ProRes data rates."))
                .font(.appCaption)
                .foregroundStyle(theme.textTertiary)
        }
    }

    // MARK: - Details

    private func detailsBlock(_ result: DiskSpeedResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()

            HStack(alignment: .firstTextBaseline, spacing: 20) {
                detailItem(
                    DiskInfoLocalization.string("Test file"),
                    DiskFormat.capacity(result.fileBytes)
                )
                detailItem(
                    DiskInfoLocalization.string("Write"),
                    String(format: "%.1f s", result.writeDuration)
                )
                detailItem(
                    DiskInfoLocalization.string("Read"),
                    String(format: "%.1f s", result.readDuration)
                )
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .foregroundStyle(theme.textTertiary)
                Text(result.targetPath)
                    .font(.appMonoCaption)
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func detailItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(theme.textSecondary)
            Text(value)
                .font(.appBodyEmphasized)
                .foregroundStyle(theme.textPrimary)
                .monospacedDigit()
        }
    }

    private var footnote: some View {
        Text(DiskInfoLocalization.string("Sustained throughput measured with a temporary file, which is deleted afterwards."))
            .font(.appCaption)
            .foregroundStyle(theme.textTertiary)
    }
}

/// 圆形速度表盘。
private struct SpeedGaugeView: View {
    @LumiTheme private var theme

    let title: String
    let bytesPerSecond: Double
    let scale: Double
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.14), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: min(1, bytesPerSecond / max(scale, 1)))
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.25), value: bytesPerSecond)

                VStack(spacing: 2) {
                    Text(gaugeNumber)
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                        .monospacedDigit()
                    Text(gaugeUnit)
                        .font(.appMonoCaption)
                        .foregroundStyle(theme.textTertiary)
                }
            }
            .frame(width: 108, height: 108)

            Text(title)
                .font(.appCaption)
                .foregroundStyle(theme.textSecondary)

            Text("0 – \(DiskFormat.speed(scale))")
                .font(.appMonoCaption)
                .foregroundStyle(theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var gaugeNumber: String {
        if bytesPerSecond >= 1024 * 1024 * 1024 {
            return String(format: "%.2f", bytesPerSecond / (1024 * 1024 * 1024))
        }
        return String(format: "%.0f", bytesPerSecond / (1024 * 1024))
    }

    private var gaugeUnit: String {
        bytesPerSecond >= 1024 * 1024 * 1024 ? "GB/s" : "MB/s"
    }
}

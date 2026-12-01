import LumiUI
import SwiftUI

struct DiskInfoView: View {
    @ObservedObject private var viewModel: DiskInfoViewModel

    init(viewModel: DiskInfoViewModel) {
        self._viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        DiskInfoDashboardView(viewModel: viewModel)
            .onAppear { viewModel.start() }
            .onDisappear { viewModel.stop() }
    }
}

private struct DiskInfoDashboardView: View {
    @LumiTheme private var theme
    @ObservedObject var viewModel: DiskInfoViewModel

    var body: some View {
        PluginSettingsScaffold(
            title: DiskInfoLocalization.string("Disk Info"),
            subtitle: DiskInfoLocalization.string("Volumes, hardware and live I/O for this Mac.")
        ) {
            VStack(alignment: .leading, spacing: 20) {
                ioCard
                speedTestSection
                volumesSection
                hardwareSection
            }
        }
    }

    // MARK: - Live I/O

    private var ioCard: some View {
        AppSettingSection(title: nil) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .foregroundStyle(theme.primary)
                    Text(DiskInfoLocalization.string("Live Disk I/O"))
                        .font(.appBodyEmphasized)
                        .foregroundStyle(theme.textPrimary)
                    Spacer()
                    AppTag(
                        viewModel.isActive
                            ? DiskInfoLocalization.string("Active")
                            : DiskInfoLocalization.string("Idle"),
                        systemImage: "circle.fill",
                        style: viewModel.isActive ? .accent : .subtle
                    )
                    AppButton(
                        DiskInfoLocalization.string("Refresh"),
                        systemImage: "arrow.clockwise",
                        style: .ghost,
                        size: .small
                    ) {
                        viewModel.reloadInventory()
                    }
                }

                HStack(alignment: .top, spacing: 24) {
                    speedMetric(
                        icon: "arrow.down.circle.fill",
                        color: theme.success,
                        title: DiskInfoLocalization.string("Read"),
                        speed: viewModel.readBytesPerSecond,
                        iops: viewModel.readIOPS
                    )
                    speedMetric(
                        icon: "arrow.up.circle.fill",
                        color: theme.warning,
                        title: DiskInfoLocalization.string("Write"),
                        speed: viewModel.writeBytesPerSecond,
                        iops: viewModel.writeIOPS
                    )
                }

                DiskIOSparkline(
                    read: viewModel.readHistory,
                    write: viewModel.writeHistory,
                    readColor: theme.success,
                    writeColor: theme.warning
                )
                .frame(height: 48)
            }
        }
    }

    private func speedMetric(
        icon: String,
        color: Color,
        title: String,
        speed: Double,
        iops: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(title)
                    .font(.appCaption)
                    .foregroundStyle(theme.textSecondary)
            }
            Text(DiskFormat.speed(speed))
                .font(.appSectionTitle)
                .foregroundStyle(theme.textPrimary)
                .monospacedDigit()
            Text(DiskFormat.iops(iops))
                .font(.appMonoCaption)
                .foregroundStyle(theme.textTertiary)
                .monospacedDigit()
        }
    }

    // MARK: - Speed Test

    private var speedTestSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionLabel(DiskInfoLocalization.string("Speed Test"))
            DiskSpeedTestCard(viewModel: viewModel.speedTest)
        }
    }

    // MARK: - Volumes

    private var volumesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionLabel(DiskInfoLocalization.string("Volumes"))

            if viewModel.volumes.isEmpty {
                AppSettingSection(title: nil) {
                    AppEmptyState(
                        icon: "externaldrive.badge.questionmark",
                        title: DiskInfoLocalization.string("No volumes found"),
                        description: DiskInfoLocalization.string("Mounted volumes will appear here.")
                    )
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 320), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(viewModel.volumes) { volume in
                        VolumeCardView(volume: volume)
                    }
                }
            }
        }
    }

    // MARK: - Hardware

    private var hardwareSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionLabel(DiskInfoLocalization.string("Hardware"))

            if viewModel.physicalDisks.isEmpty {
                AppSettingSection(title: nil) {
                    AppEmptyState(
                        icon: "internaldrive",
                        title: DiskInfoLocalization.string("No disk hardware found"),
                        description: DiskInfoLocalization.string("Physical disks will appear here.")
                    )
                }
            } else {
                ForEach(viewModel.physicalDisks) { disk in
                    PhysicalDiskCard(disk: disk)
                }
            }
        }
    }
}

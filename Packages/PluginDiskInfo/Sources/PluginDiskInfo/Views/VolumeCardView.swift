import LumiUI
import SwiftUI

struct VolumeCardView: View {
    @LumiTheme private var theme
    let volume: VolumeSnapshot

    private var tint: Color {
        switch volume.usageFraction {
        case 0.9...: return theme.error
        case 0.75...: return theme.warning
        default: return theme.primary
        }
    }

    var body: some View {
        AppSettingSection(title: nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    DonutView(
                        fraction: volume.usageFraction,
                        color: tint,
                        label: DiskFormat.percent(volume.usageFraction)
                    )
                    .frame(width: 72, height: 72)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(volume.name)
                            .font(.appBodyEmphasized)
                            .foregroundStyle(theme.textPrimary)
                            .lineLimit(1)

                        Text("\(DiskFormat.capacity(volume.used)) / \(DiskFormat.capacity(volume.total))")
                            .font(.appCaption)
                            .foregroundStyle(theme.textSecondary)
                            .monospacedDigit()

                        HStack(spacing: 6) {
                            if !volume.fileSystem.isEmpty {
                                AppTag(volume.fileSystem.uppercased(), style: .subtle)
                            }
                            AppTag(
                                volume.isInternal
                                    ? DiskInfoLocalization.string("Internal")
                                    : DiskInfoLocalization.string("External"),
                                style: .subtle
                            )
                            if volume.isReadOnly {
                                AppTag(DiskInfoLocalization.string("Read-only"), style: .subtle)
                            }
                        }
                    }

                    Spacer(minLength: 0)
                }

                Divider()

                HStack(spacing: 16) {
                    detail(
                        title: DiskInfoLocalization.string("Available"),
                        value: DiskFormat.capacity(volume.available)
                    )
                    if let purgeable = volume.purgeable, purgeable > 0 {
                        detail(
                            title: DiskInfoLocalization.string("Purgeable"),
                            value: DiskFormat.capacity(purgeable)
                        )
                    }
                    Spacer(minLength: 0)
                }

                Text(volume.mountPath)
                    .font(.appMonoCaption)
                    .foregroundStyle(theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func detail(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(theme.textTertiary)
            Text(value)
                .font(.appBodyEmphasized)
                .foregroundStyle(theme.textSecondary)
                .monospacedDigit()
        }
    }
}

struct DonutView: View {
    @LumiTheme private var theme
    let fraction: Double
    let color: Color
    let label: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(theme.textTertiary.opacity(0.18), lineWidth: 7)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 7, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Text(label)
                .font(.appMonoCaption)
                .foregroundStyle(theme.textPrimary)
                .monospacedDigit()
        }
    }
}

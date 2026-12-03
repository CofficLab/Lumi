import LumiUI
import SwiftUI
import KernelCore

public struct ProcessRow: View {
    public let process: NetworkProcess
    public let containerWidth: CGFloat

    public var body: some View {
        let horizontalPadding: CGFloat = 8
        let scrollBarWidth: CGFloat = 16
        // Calculate available width: Total - Left/Right Padding - Scrollbar
        let availableWidth = max(0, containerWidth - (horizontalPadding * 2) - scrollBarWidth)
        
        HStack(spacing: 0) {
            // Icon and Name
            HStack(spacing: 8) {
                if let icon = process.icon {
                    AppImageThumbnail(
                        image: Image(nsImage: icon),
                        size: CGSize(width: 24, height: 24),
                        shape: .none
                    )
                } else {
                    Image(systemName: "gearshape")
                        .frame(width: 24, height: 24)
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(process.name)
                        .font(.appCaptionEmphasized)
                        .lineLimit(1)
                        .foregroundColor(.primary)

                    HStack(spacing: 4) {
                        Text(String(format: pluginLocalization.string("PID: %@"), Int64(process.id)))
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)

                        if process.instanceCount > 1 {
                            Text("×\(process.instanceCount)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.secondary)
                        }

                        if process.isCurrentApp {
                            Text(pluginLocalization.string("This app"))
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        }
                    }
                }
            }
            .frame(width: availableWidth * 0.50, alignment: .leading)

            Spacer()

            // Speed columns
            SpeedText(speed: process.downloadSpeed, text: process.formattedDownload)
                .frame(width: availableWidth * 0.25, alignment: .trailing)

            SpeedText(speed: process.uploadSpeed, text: process.formattedUpload)
                .frame(width: availableWidth * 0.25, alignment: .trailing)
        }
        .padding(.horizontal, horizontalPadding)
        // Note: List rows usually don't need manual scrollBarWidth padding,
        // because content automatically avoids scrollbar or it overlays.
        // But to align with header, we use availableWidth and trailing padding.
        .padding(.trailing, scrollBarWidth) // Ensure text doesn't hit scrollbar and aligns with header
        .padding(.vertical, 4)
    }
}

public struct SpeedText: View {
    public let speed: Double
    public let text: String

    // 阈值常量
    private let thresholdOrange: Double = 1 * 1024 * 1024 // 1 MB/s
    private let thresholdRed: Double = 5 * 1024 * 1024 // 5 MB/s

    public var color: Color {
        if speed >= thresholdRed {
            return .red
        } else if speed >= thresholdOrange {
            return .orange
        } else {
            return .primary
        }
    }

    public var body: some View {
        Text(text)
            .font(.appMonoCaption)
            .foregroundColor(color)
            .lineLimit(1)
            .truncationMode(.tail)
            // .fixedSize(horizontal: true, vertical: false)
    }
}

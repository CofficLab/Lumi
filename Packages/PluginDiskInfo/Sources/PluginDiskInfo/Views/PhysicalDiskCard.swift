import LumiUI
import SwiftUI

struct PhysicalDiskCard: View {
    @LumiTheme private var theme
    let disk: PhysicalDisk

    private var specs: [(String, String)] {
        var rows: [(String, String)] = []
        append(&rows, DiskInfoLocalization.string("Vendor"), disk.vendorName)
        append(&rows, DiskInfoLocalization.string("Serial"), disk.serialNumber)
        append(&rows, DiskInfoLocalization.string("Firmware"), disk.firmwareRevision)
        append(&rows, DiskInfoLocalization.string("Medium"), disk.mediumType)
        append(&rows, DiskInfoLocalization.string("Interface"), disk.interconnect)
        append(&rows, DiskInfoLocalization.string("Location"), disk.location)
        append(&rows, DiskInfoLocalization.string("BSD"), disk.bsdName)
        return rows
    }

    var body: some View {
        AppSettingSection(title: nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: disk.isExternal ? "externaldrive.fill" : "internaldrive.fill")
                        .foregroundStyle(theme.primary)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(disk.productName ?? DiskInfoLocalization.string("Unknown Disk"))
                            .font(.appBodyEmphasized)
                            .foregroundStyle(theme.textPrimary)
                        Text(subtitle)
                            .font(.appCaption)
                            .foregroundStyle(theme.textSecondary)
                    }

                    Spacer(minLength: 8)

                    if let size = disk.size {
                        Text(DiskFormat.capacity(size))
                            .font(.appBodyEmphasized)
                            .foregroundStyle(theme.textPrimary)
                            .monospacedDigit()
                    }
                }

                if !specs.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), alignment: .topLeading),
                                  GridItem(.flexible(), alignment: .topLeading)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(specs, id: \.0) { spec in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(spec.0)
                                    .font(.appCaption)
                                    .foregroundStyle(theme.textTertiary)
                                Text(spec.1)
                                    .font(.appBodyEmphasized)
                                    .foregroundStyle(theme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }

    private var subtitle: String {
        let parts = [disk.mediumType, disk.interconnect].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? DiskInfoLocalization.string("Disk") : parts.joined(separator: " · ")
    }

    private func append(_ rows: inout [(String, String)], _ title: String, _ value: String?) {
        guard let value, !value.isEmpty else { return }
        rows.append((title, value))
    }
}

import LumiUI
import ProviderToolManager
import SwiftUI

/// 单条审批决定详情（主从布局的右栏）。
struct ApprovalAuditDetailView: View {
    @ObservedObject var viewModel: ToolManagerViewModel
    @LumiTheme private var theme

    private func L(_ key: String) -> String {
        pluginLocalization.string(key)
    }

    var body: some View {
        Group {
            if let decision = viewModel.selectedDecision {
                detail(decision)
            } else {
                AppEmptyState(
                    icon: "checkmark.shield",
                    title: L("Select a decision"),
                    description: L("Select a decision from the list to inspect its details.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Detail

    private func detail(_ decision: ApprovalAuditEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AppSettingSection(title: L("Decision Details"), titleAlignment: .leading) {
                    AppMetadataCard {
                        AppMetadataRow(title: L("Tool"), systemImage: "wrench.and.screwdriver") {
                            metadataValue(decision.toolName)
                        }
                        AppSettingsDivider()
                        AppMetadataRow(title: L("Decision"), systemImage: decision.decision == .approved ? "checkmark.circle" : "xmark.circle") {
                            AppTag(
                                decision.decision == .approved ? L("Approved") : L("Denied"),
                                systemImage: decision.decision == .approved ? "checkmark" : "xmark",
                                style: .accent
                            )
                        }
                        AppSettingsDivider()
                        AppMetadataRow(title: L("Risk Level"), systemImage: "shield") {
                            metadataValue(decision.riskLevel)
                        }
                        AppSettingsDivider()
                        AppMetadataRow(title: L("Created At"), systemImage: "calendar") {
                            metadataValue(decision.timestamp.formatted(date: .abbreviated, time: .standard))
                        }
                        if let conversationID = decision.conversationID {
                            AppSettingsDivider()
                            AppMetadataRow(title: L("Conversation"), systemImage: "bubble.left.and.bubble.right") {
                                metadataValue(conversationID.uuidString, monospace: true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func metadataValue(_ value: String, monospace: Bool = false) -> some View {
        Text(value)
            .font(.appCaption)
            .monospaced(monospace)
            .foregroundStyle(theme.textPrimary)
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
    }
}

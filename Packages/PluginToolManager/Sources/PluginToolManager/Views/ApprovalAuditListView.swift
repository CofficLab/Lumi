import LumiUI
import ProviderToolManager
import SwiftUI

/// 审批审计列表：左侧为最近的用户授权决定（主从布局的左栏）。
struct ApprovalAuditListView: View {
    @ObservedObject var viewModel: ToolManagerViewModel
    @LumiTheme private var theme

    private func L(_ key: String) -> String {
        pluginLocalization.string(key)
    }

    var body: some View {
        Group {
            if viewModel.approvalDecisions.isEmpty {
                AppEmptyState(
                    icon: "checkmark.shield",
                    title: L("No approval decisions recorded"),
                    description: L("Decisions appear here after you allow or deny a high-risk tool.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(viewModel.approvalDecisions) { decision in
                            decisionRow(decision)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .appSurface(style: .panel, cornerRadius: 0)
    }

    // MARK: - Rows

    private func decisionRow(_ decision: ApprovalAuditEntry) -> some View {
        let isSelected = viewModel.selectedDecisionID == decision.id
        let approved = decision.decision == .approved
        return AppListRow(isSelected: isSelected, action: {
            viewModel.selectDecision(id: decision.id)
        }) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: approved ? "checkmark.circle" : "xmark.circle")
                        .font(.appCaption)
                        .foregroundStyle(approved ? theme.success : theme.error)
                    Text(decision.toolName)
                        .font(.appCaptionEmphasized)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(decision.timestamp.formatted(date: .abbreviated, time: .shortened))
                        .font(.appMicro)
                        .foregroundStyle(theme.textSecondary)
                }

                Text(approved ? L("Approved") : L("Denied"))
                    .font(.appMicro)
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

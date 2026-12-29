import SwiftUI

/// 聊天工具栏入口：仅当当前供应商为 Qoder 时渲染胶囊按钮，点击弹出 PAT 与工具权限配置。
@MainActor
struct QoderToolbarEntryView: View {
    @ObservedObject var state: QoderToolbarState
    let provider: QoderProvider

    @State private var isPopoverPresented = false

    var body: some View {
        if state.isQoderSelected {
            Button {
                state.refresh()
                isPopoverPresented.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 10, weight: .medium))
                    Text("Qoder")
                        .font(.system(size: 11, weight: .medium))
                    Circle()
                        .fill(state.hasPAT ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                }
                .foregroundColor(state.hasPAT ? Color.accentColor : Color.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (state.hasPAT ? Color.accentColor : Color.orange).opacity(0.16),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .help(state.hasPAT ? "Qoder 配置（PAT 已保存）" : "Qoder 配置（尚未配置 PAT，点击设置）")
            .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
                QoderConfigView(provider: provider)
            }
            .onChange(of: isPopoverPresented) { presented in
                if !presented { state.refresh() }
            }
        } else {
            EmptyView()
        }
    }
}

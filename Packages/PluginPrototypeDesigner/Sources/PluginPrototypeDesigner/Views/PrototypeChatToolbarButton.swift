import LumiUI
import SwiftUI

/// Chat Toolbar 上的原型入口容器：当前项目没有任何原型项目时渲染 `EmptyView`。
///
/// 把「无原型时不占位」的分支收敛在视图层，按钮由插件入口动态
/// add / remove chat toolbar bar item。
struct PrototypeChatToolbarButtonContainer: View {
    @ObservedObject var workspace: WorkspaceStore

    var body: some View {
        if workspace.projects.isEmpty {
            EmptyView()
        } else {
            PrototypeChatToolbarButton(workspace: workspace)
        }
    }
}

/// Chat Toolbar 上的原型胶囊按钮：图标 + 原型数量，点击弹出原型列表。
///
/// 视觉风格对齐 `GitChatToolbarButton`。
struct PrototypeChatToolbarButton: View {
    @ObservedObject var workspace: WorkspaceStore
    @State private var isPopoverPresented = false

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            label
        }
        .buttonStyle(.plain)
        .help(PrototypeLocalization.string("Prototypes"))
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            PrototypeChatToolbarPopoverView(workspace: workspace) {
                isPopoverPresented = false
            }
        }
        .onChange(of: workspace.projectStoragePath) { _, _ in
            // 项目切换：关闭弹层，避免显示上一个项目的原型。
            isPopoverPresented = false
        }
    }

    // MARK: - Label

    private var label: some View {
        HStack(spacing: 3) {
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 10, weight: .medium))

            Text(verbatim: "\(workspace.projects.count)")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
        }
        .foregroundColor(Color.accentColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            Color.accentColor.opacity(0.22),
            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
    }
}

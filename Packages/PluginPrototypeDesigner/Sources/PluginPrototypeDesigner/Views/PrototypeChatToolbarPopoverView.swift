import KitPrototype
import LumiUI
import SwiftUI

/// Chat Toolbar 弹层：列出当前项目的原型项目，点击一行用默认浏览器打开起始屏。
struct PrototypeChatToolbarPopoverView: View {
    @LumiTheme private var theme
    @ObservedObject var workspace: WorkspaceStore
    var onOpen: () -> Void = {}

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(width: 320)
        .background(theme.surface)
        .onAppear {
            // 弹层打开时刷新，确保拿到 Agent 刚创建 / 修改的原型。
            workspace.reload()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.on.rectangle.angled")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.primary)

            Text(PrototypeLocalization.string("Prototypes"))
                .font(.system(size: 13, weight: .semibold))

            Spacer()

            Text(verbatim: "\(workspace.projects.count)")
                .font(.system(size: 10))
                .foregroundStyle(theme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if workspace.projects.isEmpty {
            Text(PrototypeLocalization.string("No prototypes yet"))
                .font(.system(size: 11))
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(workspace.projects) { project in
                        PrototypeChatToolbarRow(project: project) {
                            open(project)
                        }
                        Divider()
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 320)
        }
    }

    // MARK: - Actions

    private func open(_ project: PrototypeProject) {
        workspace.openInBrowser(project: project)
        onOpen()
    }
}

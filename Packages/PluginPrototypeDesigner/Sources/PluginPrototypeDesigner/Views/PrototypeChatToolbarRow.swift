import KitPrototype
import LumiUI
import SwiftUI

/// Chat Toolbar 弹层中的原型项目行：点击用默认浏览器打开起始屏。
///
/// 没有屏幕的项目禁用点击（起始屏不存在，无 HTML 可打开）。
struct PrototypeChatToolbarRow: View {
    @LumiTheme private var theme
    let project: PrototypeProject
    let onOpen: () -> Void

    // MARK: - Body

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textTertiary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)

                    // 由已本地化片段与数据拼成的摘要，不走 LocalizedStringKey。
                    Text(verbatim: "\(project.screens.count) \(PrototypeLocalization.string("screens")) · \(project.device.kind.displayName)")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "safari")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(project.resolvedStartScreen == nil)
        .help(PrototypeLocalization.string("Open in Browser"))
    }
}

// MARK: - 预览

#Preview {
    PrototypeChatToolbarRow(
        project: PrototypeProject(
            id: "preview",
            title: "Checkout Flow",
            style: .wireframe,
            device: PrototypeDeviceKind.iPhone15Pro.preset!,
            screens: [
                PrototypeScreen(id: "01-home", title: "首页", order: 0),
            ]
        ),
        onOpen: {}
    )
    .frame(width: 320)
}

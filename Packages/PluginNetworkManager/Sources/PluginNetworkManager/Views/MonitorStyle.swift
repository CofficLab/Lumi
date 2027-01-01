import LumiUI
import SwiftUI

/// 菜单栏监控弹层共享的 LumiUI 布局与视觉规格。
///
/// 数值与 `LumiPluginDevice` 的同名内部规格保持一致，确保 CPU / 内存 / 网络
/// 区块叠在同一个 280pt 菜单栏弹窗里时字号、色板、卡片边距与行高完全对齐。
enum MonitorLayout {
    static let processValueWidth: CGFloat = 68
    static let processBarWidth: CGFloat = 40
    static let graphHeight: CGFloat = 180
    static let processListHeight: CGFloat = 180
    static let rangeControlWidth: CGFloat = 180
    static let yAxisWidth: CGFloat = 40
    static let cardCornerRadius: CGFloat = 8
}

/// 主弹窗行头部：16pt 图标槽 + 标题（`.appSectionTitle`）+ 右侧主读数。
struct MonitorSectionHeader<Trailing: View>: View {
    @LumiTheme private var theme

    let title: String
    let systemImage: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.appCaptionEmphasized)
                .foregroundStyle(theme.primary)
                .frame(width: 16, alignment: .center)

            Text(title)
                .font(.appSectionTitle)
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            trailing()
        }
    }
}

extension MonitorSectionHeader where Trailing == EmptyView {
    init(title: String, systemImage: String) {
        self.init(title: title, systemImage: systemImage) {
            EmptyView()
        }
    }
}

/// 详情弹层带时间范围切换的头部：LumiUI `AppSectionLabel` + `AppSegmentedControl`。
struct MonitorDetailHeader: View {
    let title: String
    let options: [String]
    let selection: Binding<Int>

    var body: some View {
        HStack(spacing: 8) {
            AppSectionLabel(title)

            Spacer(minLength: 8)

            AppSegmentedControl(
                options,
                selection: selection,
                maxWidth: MonitorLayout.rangeControlWidth
            )
        }
    }
}

/// 详情弹层的圆角浅底色容器，统一卡片背景与边距基准。
struct MonitorCard<Content: View>: View {
    @LumiTheme private var theme

    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: MonitorLayout.cardCornerRadius, style: .continuous)
                    .fill(theme.textSecondary.opacity(0.06))
            )
            .frame(height: height)
    }
}

/// 详情弹层的进程列表容器：固定高度、浅底色卡片，内部使用懒加载栈避免高频全量物化。
struct MonitorProcessListCard<Content: View>: View {
    @LumiTheme private var theme

    let isEmpty: Bool
    let emptyText: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        MonitorCard(height: MonitorLayout.processListHeight) {
            if isEmpty {
                Text(emptyText)
                    .font(.appCaption)
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        content()
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

/// 历史趋势悬浮提示卡片外壳：与 Device 趋势图共用同一字体、内边距与阴影。
struct MonitorTooltipCard<Content: View>: View {
    @LumiTheme private var theme

    let dateText: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dateText)
                .font(.appCaptionEmphasized)
                .foregroundStyle(theme.textPrimary)

            HStack(spacing: 8) {
                content()
            }
        }
        .padding(8)
        .background(Material.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(theme.textSecondary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1)
    }
}

/// Tooltip 内的单条「色点 + 数值」。
struct MonitorTooltipValue: View {
    @LumiTheme private var theme

    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)

            Text(text)
                .font(.appMonoCaption)
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .fixedSize()
        }
    }
}

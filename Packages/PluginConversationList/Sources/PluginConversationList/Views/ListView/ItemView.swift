import LumiUI
import ProviderConversation
import ProviderConversationState
import SwiftUI

/// 会话项视图
struct ItemView: View {
    @LumiTheme private var theme: any LumiUITheme

    let conversation: ConversationSummary
    /// 渲染相对时间的基准时刻。列表用周期性 tick 驱动整表重算，
    /// 空闲时「刚刚」等文本才会随时间前进（#638）。
    var now: Date = Date()
    let conversationState: ConversationStateSnapshot?
    let isSelected: Bool
    let needsAttention: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void
    /// 该会话当前是否可以被停止（回合 running / suspended）。
    ///
    /// - Important: 这是**闭包**而不是值。菜单内容在右键打开的那一刻才求值，
    ///   因此判定反映的是用户右键当下的真实回合状态，而不是视图最后一次
    ///   重绘时的快照。回合开始/结束未必会触发本行重绘，传值会读到过期状态。
    let canStop: () -> Bool
    let onStop: () -> Void

    var body: some View {
        AppListRow(isSelected: isSelected, action: {
            onSelect()
        }) {
            content
        }
        // Attach the menu to the row itself. Attaching it to `content` puts it
        // inside AppListRow's Button label, and the button consumes the
        // right-click before SwiftUI can present the menu on macOS.
        .contextMenu {
            // - Important: 「停止当前对话」停的是**本行**的会话，不是当前选中会话。
            //   仅在回合 running / suspended 时出现——空闲时显示一个点了没反应的
            //   按钮比不显示更糟。
            if canStop() {
                Button {
                    onStop()
                } label: {
                    Label(pluginLocalization.string("Stop current conversation"), systemImage: "stop.circle")
                }
            }

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label(pluginLocalization.string("Delete"), systemImage: "trash")
            }
        }
        // Important: 必须合并子元素并显式给出可访问性名称与标识。
        //
        // 此前本文件没有任何 accessibility 修饰，行是 `Button` 内嵌
        // `HStack`（标题 + provider + 模型 + 项目 + 时间等若干 `Text`）。
        // SwiftUI 不会为这种组合自动合成行级元素，结果是：
        //   - 屏幕阅读器用户**读不到会话标题**（真实无障碍缺陷）；
        //   - UI 测试无法按标题定位会话行，只能盲点坐标。
        // 两者是同一个根因，因此在这里一并修。
        //
        // - Note: label 用 `.combine` 把子文本拼进来，并额外显式赋值，
        //   保证标题一定出现在可访问性名称里（combine 在子元素过多时
        //   可能只截断拼接，标题必须由我们自己保证在场）。
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(ConversationListAccessibility.itemID)
        .accessibilityLabel(ConversationListAccessibility.rowLabel(for: conversation))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var content: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ConversationRowTitle.resolve(conversation.title))
                    .font(.appMicroEmphasized)
                    .foregroundColor(theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let providerID = conversation.providerID {
                    HStack(spacing: 4) {
                        Text(providerID)
                            .font(.footnote)
                            .foregroundColor(theme.textTertiary)

                        if let modelName = conversation.modelName, !modelName.isEmpty {
                            Text("·")
                                .foregroundColor(theme.textTertiary)
                            Text(modelName)
                                .font(.footnote)
                                .foregroundColor(theme.textTertiary)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                }

                HStack(spacing: 4) {
                    // 自动化程度：置于第三行首位，仅显示图标。
                    if let automationLevel = conversation.automationLevel {
                        Image(systemName: automationLevel.iconName)
                            .font(.footnote)
                            .foregroundColor(theme.textTertiary)

                        Text("·")
                            .foregroundColor(theme.textTertiary)
                    }

                    if let projectPath = conversation.projectPath {
                        Text(URL(fileURLWithPath: projectPath).lastPathComponent)
                            .font(.footnote)
                            .foregroundColor(theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text("·")
                            .foregroundColor(theme.textTertiary)
                    }

                    Text(conversation.lastMessageAt.relativeTime(now: now))
                        .font(.footnote)
                        .foregroundColor(theme.textTertiary)
                }
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) { statusIndicator }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        if conversationState?.authorizationState == .required {
            stateIcon("exclamationmark.shield.fill", color: .orange)
        } else {
            switch conversationState?.agentLoopState {
            case .running:
                pulsingAttentionDot
            case .suspended:
                stateIcon("pause.circle.fill", color: .orange)
            case .failed:
                stateIcon("exclamationmark.triangle.fill", color: .red)
            case .completed, .cancelled, .idle, nil:
                if needsAttention { attentionDot }
            }
        }
    }

    private func stateIcon(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.top, 3)
            .padding(.trailing, 2)
            .allowsHitTesting(false)
    }

    private var attentionDot: some View {
        dotCore(color: .green)
            .padding(.top, 3)
            .padding(.trailing, 2)
            .allowsHitTesting(false)
    }

    private var pulsingAttentionDot: some View {
        ZStack {
            // 蓝色与「已结束待查看」的绿点明确区分，避免状态混淆。
            dotCore(color: .blue)

            // - Important: 相位必须交给 `phaseAnimator` 声明式驱动，不要改回
            //   `@State` + `onAppear` + `repeatForever` 的手写脉冲。
            //   手写版只在视图**首次挂载**时启动一次动画，而 `@State` 会跨挂载
            //   存活：行在同一会话的第二回合、或光环被 `statusIndicator` 的
            //   分支切换重建时，`onAppear` 里的 guard 会直接返回，光环就永久停在
            //   放大/透明的高位——用户看到的就是一个**不再呼吸的静态蓝点**。
            //   `phaseAnimator` 的相位由 SwiftUI 自己维护，与视图重建无关。
            Circle()
                .stroke(Color.blue.opacity(0.75), lineWidth: 1)
                .frame(width: 6, height: 6)
                .phaseAnimator([false, true]) { ring, phase in
                    ring
                        .scaleEffect(phase ? 3.2 : 1)
                        .opacity(phase ? 0 : 0.75)
                } animation: { _ in
                    .easeOut(duration: 1.1)
                }
        }
        .frame(width: 22, height: 22)
        .padding(.top, -5)
        .padding(.trailing, -6)
        .allowsHitTesting(false)
    }

    private func dotCore(color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
    }
}

// MARK: - 预览

/// 预览三档自动化等级下的会话卡片，用于目视检查第三行等级标签的显示效果。
#Preview("会话卡片 · 自动化等级") {
    VStack(spacing: 4) {
        ForEach(AutomationLevel.allCases) { level in
            ItemView(
                conversation: ConversationSummary(
                    id: UUID(),
                    title: "MiniMax 刷新模型后的默认上下文大小",
                    preview: "",
                    createdAt: Date(),
                    updatedAt: Date(),
                    verbosity: .standard,
                    reasoningEffort: nil,
                    language: .chinese,
                    automationLevel: level,
                    providerID: "minimax-tokenpl",
                    modelName: "MiniMax-M3.1-Fl",
                    projectPath: "/Users/colorfy/Code/CofficLab/Lumi",
                    parentConversationID: nil
                ),
                conversationState: nil,
                isSelected: false,
                needsAttention: false,
                onSelect: {},
                onDelete: {},
                canStop: { false },
                onStop: {}
            )
        }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .frame(width: 340)
    .background(Color.gray.opacity(0.12))
}

/// 预览「回合运行中」的呼吸蓝点。
///
/// 这个指示器的价值就是**动**，静态截图看不出对错，只能靠预览/真机目视确认：
/// 光环应该一直在 6pt → 19pt 之间放大淡出。
#Preview("会话卡片 · 运行中指示器") {
    let conversationID = UUID()
    ItemView(
        conversation: ConversationSummary(
            id: conversationID,
            title: "正在执行的会话",
            preview: "",
            createdAt: Date(),
            updatedAt: Date(),
            verbosity: .standard,
            reasoningEffort: nil,
            language: .chinese,
            automationLevel: .build,
            providerID: "aliyun-tokenplan",
            modelName: "deepseek-v4.1-flash-1017",
            projectPath: "/Users/colorfy/Code/CofficLab/Lumi",
            parentConversationID: nil
        ),
        conversationState: ConversationStateSnapshot(
            conversationID: conversationID,
            agentLoopState: .running
        ),
        isSelected: false,
        needsAttention: false,
        onSelect: {},
        onDelete: {},
        canStop: { true },
        onStop: {}
    )
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .frame(width: 340)
    .background(Color.gray.opacity(0.12))
}

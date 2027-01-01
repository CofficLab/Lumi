import ProviderConversation
import SwiftUI

/// 对话列表视图：
/// - 分页加载（每页 40），滚动到底自动加载下一页；
/// - 稳定顺序（ConversationStableOrder）：已显示对话位置不随消息/点击查看变化，仅新建对话插入顶部；
/// - 乐观选中：点击时立刻高亮，再与管理器真实状态对齐；
/// - 首次加载显示骨架屏，已有内容刷新时保持旧列表可见；
/// - 对话变化（增删/标题/项目迁移）由 ViewModel 内部观察并自动刷新。
///
/// View 只依赖 `ConversationListViewModel`，不持有任何 Provider / Observer。
/// 列表底部分页区形态：只在真正翻页时显示转圈，空闲用透明触发器，失败给重试按钮。
enum ConversationListFooterMode: Equatable {
    case loading
    case retry
    case loadTrigger
    case hidden

    static func mode(hasMore: Bool, isLoadingMore: Bool, hasLoadError: Bool) -> Self {
        guard hasMore else { return .hidden }
        if isLoadingMore { return .loading }
        if hasLoadError { return .retry }
        return .loadTrigger
    }
}

struct ListView: View {
    /// 相对时间的周期性 tick：列表空闲时也要驱动重算，否则「刚刚」等
    /// 文本会一直停留在上一次无关重绘的值（#638）。static 保证所有
    /// 渲染轮次共享同一个 Timer。
    private static let relativeTimeTick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    @ObservedObject private var viewModel: ConversationListViewModel
    @State private var timeTick = Date()

    init(viewModel: ConversationListViewModel) {
        self.viewModel = viewModel
    }

    var body: some View {
        VStack(spacing: 0) {
            mainContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onReceive(Self.relativeTimeTick) { tick in
            timeTick = tick
        }
        .task {
            await viewModel.loadInitialIfNeeded()
        }
        .task(id: viewModel.resolvedProjectPath) {
            await viewModel.loadInitialIfNeeded()
        }
        // 项目切换或列表结构变化时刷新。
        .onChange(of: viewModel.resolvedProjectPath) { _ in
            Task { @MainActor in
                await viewModel.reload()
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if viewModel.isLoading {
            ListLoadingView()
        } else if viewModel.conversations.isEmpty {
            if viewModel.hasLoadError {
                ListErrorView(onRetry: {
                    Task { await viewModel.reload() }
                })
            } else {
                ListEmptyView()
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(viewModel.conversations, id: \.id) { conversation in
                        ItemView(
                            conversation: conversation,
                            now: timeTick,
                            conversationState: viewModel.conversationState(for: conversation.id),
                            isSelected: (viewModel.immediateSelectionID ?? viewModel.selectedConversationID) == conversation.id,
                            needsAttention: viewModel.needsAttention(for: conversation.id),
                            onSelect: {
                                viewModel.selectConversation(id: conversation.id)
                            },
                            onDelete: {
                                viewModel.deleteConversation(id: conversation.id)
                            },
                            canStop: {
                                viewModel.canStopConversation(id: conversation.id)
                            },
                            onStop: {
                                viewModel.stopConversation(id: conversation.id)
                            }
                        )
                    }

                    switch ConversationListFooterMode.mode(
                        hasMore: viewModel.hasMore,
                        isLoadingMore: viewModel.isLoadingMore,
                        hasLoadError: viewModel.hasLoadError
                    ) {
                    case .loading:
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    case .retry:
                        Button(pluginLocalization.string("Retry")) {
                            Task { await viewModel.loadNextPage() }
                        }
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    case .loadTrigger:
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .frame(height: 4)
                            .onAppear {
                                Task { await viewModel.loadNextPage() }
                            }
                    case .hidden:
                        EmptyView()
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
            .scrollContentBackground(.hidden)
            // 给容器一个稳定标识：UI 测试需要把查询范围收窄到列表内部，
            // 否则「按标题定位会话」会误命中消息列表正文里的同名文本
            // （实测夹具文案「大会话问题 N」就同时出现在消息区）。
            .accessibilityIdentifier(ConversationListAccessibility.listID)
        }
    }
}

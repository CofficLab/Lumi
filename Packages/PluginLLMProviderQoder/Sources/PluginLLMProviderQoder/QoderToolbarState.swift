import Combine
import Foundation
import KitLLM

/// 工具栏入口可见性判定：优先当前选中会话绑定的供应商，未绑定时回退全局选中供应商。
enum QoderToolbarVisibility {
    static func effectiveProviderID(conversationProviderID: String?, globalProviderID: String?) -> String? {
        conversationProviderID ?? globalProviderID
    }
}

@MainActor
final class QoderToolbarState: ObservableObject {
    @Published private(set) var isQoderSelected = false
    @Published private(set) var hasPAT = false

    private let resolveProviderID: @MainActor () -> String?
    private let checkHasPAT: @MainActor () -> Bool

    init(
        resolveProviderID: @escaping @MainActor () -> String?,
        checkHasPAT: @escaping @MainActor () -> Bool
    ) {
        self.resolveProviderID = resolveProviderID
        self.checkHasPAT = checkHasPAT
    }

    func refresh() {
        let selected = resolveProviderID() == QoderProvider.providerIDConstant
        if selected != isQoderSelected { isQoderSelected = selected }
        let pat = checkHasPAT()
        if pat != hasPAT { hasPAT = pat }
    }
}

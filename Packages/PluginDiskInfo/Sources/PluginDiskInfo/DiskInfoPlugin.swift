import KernelCore
import ProviderActivityBar
import ProviderContentView
import ProviderRailView
import ProviderRootView
import ProviderToolbar
import SwiftUI

/// 磁盘信息插件。
///
/// 在 ActivityBar 增加「磁盘信息」入口，主内容展示本机的卷容量、物理磁盘
/// 硬件信息与实时读写速率。只读展示，不做任何清理或修改磁盘的操作。
@MainActor
public final class DiskInfoPlugin: SuperPlugin {
    public let id = "com.coffic.lumi.plugin.disk-info"
    public let order = 260
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.disk-info",
        name: DiskInfoLocalization.string("Disk Info"),
        description: DiskInfoLocalization.string("Show volumes, disk hardware and live I/O for this Mac."),
        category: .system,
        stage: .preview,
        policy: .enabledByDefault
    )

    private var viewModel: DiskInfoViewModel?

    public init() {}

    public func onBoot(kernel: KernelCoreContainer) throws {
        let viewModel = DiskInfoViewModel()
        self.viewModel = viewModel

        let contentView = kernel.resolveProvider((any ContentViewProviding).self)
        let railView = kernel.resolveProvider((any RailViewProviding).self)
        let rootView = kernel.resolveProvider((any RootViewProviding).self)
        let toolbar = kernel.resolveProvider((any ToolbarProviding).self)

        if let activityBar = kernel.resolveProvider((any ActivityBarProviding).self) {
            let entryID = "\(id).entry"
            activityBar.addItems([
                ActivityBarItem(
                    id: entryID,
                    title: DiskInfoLocalization.string("Disk Info"),
                    systemImage: "internaldrive",
                    order: order,
                    ownerPluginID: id
                ) { state in
                    if state == .activated {
                        toolbar?.setVisibleCategories([.global, .system])
                        contentView?.setContentView(AnyView(DiskInfoView(viewModel: viewModel)))
                        rootView?.setRailView(nil)
                        rootView?.setContentHeaderViewHidden(true)
                    } else {
                        toolbar?.setVisibleCategories(Set(ToolbarItemCategory.allCases))
                        rootView?.setRailView(railView?.makeRailView())
                        rootView?.setRailViewVisible(railView?.hasVisibleTabs ?? false)
                        rootView?.setContentHeaderViewHidden(false)
                    }
                },
            ])
        } else {
            contentView?.setContentView(AnyView(DiskInfoView(viewModel: viewModel)))
        }
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        viewModel?.stop()
        viewModel = nil

        let activityBar = kernel.resolveProvider((any ActivityBarProviding).self)
        activityBar?.removeItems(ids: ["\(id).entry"])

        let rootView = kernel.resolveProvider((any RootViewProviding).self)
        let railView = kernel.resolveProvider((any RailViewProviding).self)
        rootView?.setRailView(railView?.makeRailView())
        rootView?.setRailViewVisible(railView?.hasVisibleTabs ?? false)
        rootView?.setContentHeaderViewHidden(false)

        if activityBar == nil || activityBar?.activeItemID == nil {
            kernel.resolveProvider((any ContentViewProviding).self)?.setContentView(nil)
        }
    }
}

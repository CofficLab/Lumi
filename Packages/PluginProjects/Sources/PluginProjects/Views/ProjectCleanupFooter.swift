import LumiUI
import SwiftUI

/// 项目弹层底部的失效项目清理条。
///
/// 两态就地切换：常态给出失效数量与「清理」入口；点清理后变成二次确认。
/// 用弹层内确认而不是 `alert`——popover 在 macOS 上是独立窗口，系统弹窗
/// 容易脱离弹层出现，就地确认也不会遮住用户要核对的列表。
///
/// - Note: `count` 始终是全部失效项目数，不随搜索过滤变化，
///   避免用户以为只清理了筛出来的那几条。
struct ProjectCleanupFooter: View {
    let count: Int
    let cleanup: () -> Void

    @State private var isConfirming: Bool

    /// - Parameter startsConfirming: 初始是否处于二次确认态。仅供预览与 UI 测试
    ///   构造确认态用，正常调用不传（默认常态）。
    init(count: Int, startsConfirming: Bool = false, cleanup: @escaping () -> Void) {
        self.count = count
        self.cleanup = cleanup
        self._isConfirming = State(initialValue: startsConfirming)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if isConfirming {
                confirmation
            } else {
                bar
            }
        }
    }

    // MARK: - 常态

    private var bar: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)

            Text(String(format: pluginLocalization.string("%lld projects missing"), count))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            AppButton(pluginLocalization.string("Clean Up"), systemImage: "trash", size: .small) {
                isConfirming = true
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 二次确认

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: pluginLocalization.string("Remove %lld missing projects?"), count))
                    .font(.system(size: 11, weight: .semibold))
                Text(pluginLocalization.string("Only the list entries are removed. No files on disk are touched."))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                AppButton(pluginLocalization.string("Cancel"), size: .small) {
                    isConfirming = false
                }
                AppButton(pluginLocalization.string("Remove"), style: .destructive, size: .small) {
                    isConfirming = false
                    cleanup()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

// MARK: - 预览

#Preview("失效项目清理条") {
    ProjectCleanupFooter(count: 3) {}
        .frame(width: 320)
        .padding(.vertical, 12)
}

#Preview("失效项目清理条 · 二次确认") {
    ProjectCleanupFooter(count: 3, startsConfirming: true) {}
        .frame(width: 320)
        .padding(.vertical, 12)
}
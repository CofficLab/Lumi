import Foundation
import LumiLocalizationKit

/// 插件作用域的本地化服务（绑定本模块资源 bundle）。
///
/// 由原 `LumiPluginLocalization` 转发 shim 收敛而来；调用点使用 `pluginLocalization.string(_:)`。
public let pluginLocalization = PluginLocalization(bundle: .module)

extension PluginLocalization {
    /// Singular/plural key selection for count labels (matches the PR #7
    /// ProviderSettings convention). Returns the resolved format string;
    /// call sites fill the %lld placeholder with String(format:).
    public func count(_ singular: String, _ plural: String, for count: Int) -> String {
        string(count == 1 ? singular : plural)
    }
}

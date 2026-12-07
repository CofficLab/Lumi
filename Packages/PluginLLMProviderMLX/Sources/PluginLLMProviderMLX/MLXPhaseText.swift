import Foundation

/// MLX 阶段文案的本地化解析（绑定本包资源 bundle）。
enum MLXPhaseText {
    static let bundle: Bundle = .module

    static func string(_ key: String) -> String {
        NSLocalizedString(key, bundle: bundle, comment: "")
    }
}

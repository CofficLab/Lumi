import Foundation

/// 保存非敏感配置（自定义 CLI 路径、工具权限档位）到 UserDefaults；PAT 走钥匙串，绝不落 UserDefaults。
final class QoderSettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "QoderProvider.CustomCLIPath"
    private let toolModeKey = "QoderProvider.ToolMode"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var customCLIPath: String {
        get { defaults.string(forKey: key) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                defaults.removeObject(forKey: key)
            } else {
                defaults.set(trimmed, forKey: key)
            }
        }
    }

    var toolMode: QoderToolMode {
        get {
            guard let raw = defaults.string(forKey: toolModeKey) else { return .chatOnly }
            return QoderToolMode(rawValue: raw) ?? .chatOnly
        }
        set {
            defaults.set(newValue.rawValue, forKey: toolModeKey)
        }
    }
}

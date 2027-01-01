import Foundation
import LumiLocalizationKit

public enum DatabaseViewerLocalization {
    public static func string(_ key: String, locale: Locale = .current) -> String {
        LumiLocalization.string(key, bundle: .module, locale: locale)
    }

    public static func format(_ key: String, _ arguments: CVarArg..., locale: Locale = .current) -> String {
        String(format: string(key, locale: locale), locale: locale, arguments: arguments)
    }
}

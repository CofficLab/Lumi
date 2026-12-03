import Foundation
import Testing
@testable import TextActionsPlugin

/// PluginTextActions 目录补全的契约（11 项 gate 发现清零后的回归兜底）。
///
/// 历史问题：文本操作浮层/设置开关/关于页的 11 个英文 key 缺 `en` 值
/// （en 是源语言却回退 key 显示），其中 10 个还缺 zh-Hant/zh-HK/zh-TW。
/// 本套断言补全后的硬性条件：en ≡ key、5 种语言齐全、zh-Hans 译文保持
/// 原样、占位符各语言一致。`'Lumi'` 目录条目为品牌名占位（源码硬编码
/// `Text("Lumi")`，非 pluginLocalization key），不属于本契约。
@Suite("PluginTextActions 目录补全完整性")
struct TextActionsCatalogIntegrityTests {
    private static let requiredLanguages = ["en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW"]

    /// 补全后的关键可见文案（en 源 key）。
    private static let completedKeys = [
        "Copied",
        "Copy",
        "Copy Translation",
        "Enable selected-text actions",
        "No translation provider is configured.",
        "Retry",
        "Search",
        "Translate",
        "Translating…",
        "Translation",
        "Translation Failed",
    ]

    /// 既有 zh-Hans 译文必须原样保留（抽查代表 key）。
    private static let preservedChineseSamples = [
        "Copy": "复制",
        "Retry": "重试",
        "Translation Failed": "翻译失败",
        "No translation provider is configured.": "尚未配置翻译模型，请先在模型设置中选择要使用的模型。",
    ]

    @Test("补全 key 以英文为源且五种语言齐全")
    func completedKeysAreEnglishSourcedAndComplete() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.completedKeys {
            let entry = try #require(catalog[key], "「\(key)」未进入 xcstrings，但源码已使用")
            #expect(entry.localizations["en"] == key, "「\(key)」en 值应与 key 一致")
            let missing = Self.requiredLanguages.filter { entry.localizations[$0] == nil }
            #expect(missing.isEmpty, "「\(key)」缺少语言：\(missing.sorted().joined(separator: ", "))")
            let chinese = CharacterSet(charactersIn: "\u{4E00}"..."\u{9FFF}")
            #expect(entry.localizations["en"]!.rangeOfCharacter(from: chinese) == nil, "「\(key)」en 值不应包含中文")
        }
    }

    @Test("既有中文译文不被覆盖")
    func existingChineseTranslationsPreserved() throws {
        let catalog = try Self.loadCatalog()
        for (key, expected) in Self.preservedChineseSamples {
            let actual = try #require(catalog[key]?.localizations["zh-Hans"], "「\(key)」应保留 zh-Hans 译文")
            #expect(actual == expected, "「\(key)」的 zh-Hans 译文被意外改动")
        }
        #expect(catalog["Enable selected-text actions"]?.localizations["zh-Hant"] == "啟用選取文字操作")
    }

    @Test("带占位符的 key 各语言占位符数量一致")
    func placeholdersConsistent() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.completedKeys where key.contains("%") {
            guard let entry = catalog[key], let en = entry.localizations["en"] else { continue }
            let count = en.components(separatedBy: "%").count - 1
            for language in Self.requiredLanguages {
                guard let translated = entry.localizations[language] else { continue }
                #expect(
                    translated.components(separatedBy: "%").count - 1 == count,
                    "「\(key)」在 \(language) 的占位符数量与 en 不一致"
                )
            }
        }
    }

    // MARK: - Helpers

    private struct CatalogEntry {
        var localizations: [String: String]
    }

    private static func loadCatalog() throws -> [String: CatalogEntry] {
        let url = try #require(Self.catalogURL(), "找不到本包的 xcstrings 资源文件")
        let data = try Data(contentsOf: url)
        let value = try JSONSerialization.jsonObject(with: data)
        let root = try #require(value as? [String: Any], "xcstrings 根节点不是 JSON 对象")
        let strings = try #require(root["strings"] as? [String: Any], "xcstrings 缺少 strings 节点")

        var result: [String: CatalogEntry] = [:]
        for (key, value) in strings {
            guard let node = value as? [String: Any] else {
                result[key] = CatalogEntry(localizations: [:])
                continue
            }
            let raw = (node["localizations"] as? [String: Any]) ?? [:]
            var localizations: [String: String] = [:]
            for (language, unit) in raw {
                guard let unit = unit as? [String: Any],
                      let stringUnit = unit["stringUnit"] as? [String: Any],
                      let text = stringUnit["value"] as? String else { continue }
                localizations[language] = text
            }
            result[key] = CatalogEntry(localizations: localizations)
        }
        return result
    }

    private static func catalogURL() -> URL? {
        // 测试文件可能在 Tests/ 根或 Tests/TextActionsPluginTests/ 子目录：
        // 逐级向上直到找到包根的 Resources/Localizable.xcstrings。
        var directory = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            directory.deleteLastPathComponent()
            let url = directory
                .appendingPathComponent("Resources")
                .appendingPathComponent("Localizable.xcstrings")
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }
}

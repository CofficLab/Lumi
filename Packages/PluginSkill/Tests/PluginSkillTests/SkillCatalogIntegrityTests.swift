import Foundation
import Testing
@testable import PluginSkill

/// Contract for the PluginSkill localization fixes (regression net for the gate
/// findings cleared in the count-keys slice).
@Suite("PluginSkill catalog integrity")
struct SkillCatalogIntegrityTests {
    private static let requiredLanguages = ["en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW"]

    private static let keys = ["No skills available", "%lld available skill", "%lld available skills"]

    private static let legacyChineseKeys = ["%lld 个可用技能", "无可用技能"]

    /// The renamed empty-state key must keep its existing zh values byte-for-byte
    /// (the traditional locales intentionally hold the pre-existing text).
    private static let preservedChineseSamples: [String: String] = [
        "No skills available": "无可用技能",
        "%lld available skill": "%lld 个可用技能",
        "%lld available skills": "%lld 个可用技能",
    ]

    @Test("Keys are English-sourced and complete in all five languages")
    func keysAreEnglishSourcedAndComplete() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.keys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            #expect(entry.localizations["en"] == key, "'\(key)' en value must equal the key")
            let missing = Self.requiredLanguages.filter { entry.localizations[$0] == nil }
            #expect(missing.isEmpty, "'\(key)' is missing languages: \(missing.sorted().joined(separator: ", "))")
        }
    }

    @Test("Legacy Chinese catalog keys were removed")
    func legacyChineseKeysRemoved() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.legacyChineseKeys {
            #expect(catalog[key] == nil, "Legacy Chinese key '\(key)' should have been migrated")
        }
    }

    @Test("Chinese translations are preserved on the migrated keys")
    func chineseTranslationsPreserved() throws {
        let catalog = try Self.loadCatalog()
        for (key, expected) in Self.preservedChineseSamples {
            let actual = try #require(catalog[key]?.localizations["zh-Hans"], "'\(key)' must keep its zh-Hans value")
            #expect(actual == expected, "'\(key)' zh-Hans value was unexpectedly changed")
        }
        // Byte-for-byte preservation of the renamed empty-state entry.
        let entry = try #require(catalog["No skills available"])
        for language in ["zh-Hans", "zh-Hant", "zh-HK", "zh-TW"] {
            #expect(entry.localizations[language] == "无可用技能", "'No skills available' \(language) value was unexpectedly changed")
        }
    }

    @Test("count() selects the singular key for 1 and the plural key otherwise")
    func countSelectsSingularAndPluralKeys() {
        let singular = "%lld available skill"
        let plural = "%lld available skills"
        #expect(pluginLocalization.count(singular, plural, for: 1) == pluginLocalization.string(singular))
        #expect(pluginLocalization.count(singular, plural, for: 0) == pluginLocalization.string(plural))
        #expect(pluginLocalization.count(singular, plural, for: 2) == pluginLocalization.string(plural))
        #expect(pluginLocalization.count(singular, plural, for: 1) != pluginLocalization.string(plural))
    }

    // MARK: - Helpers

    private struct CatalogEntry {
        var localizations: [String: String]
    }

    private static func loadCatalog() throws -> [String: CatalogEntry] {
        let url = try #require(catalogURL(), "Could not locate this package's Localizable.xcstrings")
        let data = try Data(contentsOf: url)
        let value = try JSONSerialization.jsonObject(with: data)
        let root = try #require(value as? [String: Any], "xcstrings root is not a JSON object")
        let strings = try #require(root["strings"] as? [String: Any], "xcstrings has no strings node")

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

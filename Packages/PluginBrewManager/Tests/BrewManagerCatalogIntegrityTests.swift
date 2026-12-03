import Foundation
import Testing
@testable import BrewManagerPlugin

/// Contract for the PluginBrewManager catalog fixes (regression net for the
/// 9 localization-gate findings cleared in this slice).
///
/// Historical problem: 8 user-visible strings interpolated values directly
/// into localization keys (for example "Refresh failed: \(error)"), so the
/// keys never existed in the catalog and always displayed untranslated
/// English. They now use format keys ("Refresh failed: %@") resolved through
/// `String(format:)`. The 'cask' entry was missing its `en` value. This suite
/// pins the fixed conditions: en ≡ key, all five supported languages present,
/// placeholder parity across languages, and unchanged existing Chinese
/// translations.
@Suite("PluginBrewManager catalog integrity")
struct BrewManagerCatalogIntegrityTests {
    private static let requiredLanguages = ["en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW"]

    /// The 8 format keys migrated from interpolated keys to format strings.
    private static let migratedFormatKeys = [
        "Refresh failed: %@",
        "Search failed: %@",
        "Installation failed: %@",
        "Uninstallation failed: %@",
        "Update failed: %@",
        "Batch update failed: %@",
        "Version: %@",
        "Installed: %@",
    ]

    /// Existing zh-Hans translations that must remain byte-identical.
    private static let preservedChineseSamples: [String: String] = [
        "Refresh": "刷新",
        "Install": "安装",
        "Uninstall": "卸载",
        "Update All": "更新全部",
        "No packages installed": "未安装任何包",
    ]

    @Test("Migrated format keys are English-sourced and complete in all five languages")
    func migratedKeysAreEnglishSourcedAndComplete() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.migratedFormatKeys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            #expect(entry.localizations["en"] == key, "'\(key)' en value must equal the key")
            let missing = Self.requiredLanguages.filter { entry.localizations[$0] == nil }
            #expect(missing.isEmpty, "'\(key)' is missing languages: \(missing.sorted().joined(separator: ", "))")
        }
    }

    @Test("The 'cask' catalog entry has an explicit en value")
    func caskEntryHasEnglishValue() throws {
        let catalog = try Self.loadCatalog()
        let entry = try #require(catalog["cask"], "'cask' is missing from the xcstrings catalog")
        #expect(entry.localizations["en"] == "cask")
    }

    @Test("Existing Chinese translations are preserved")
    func existingChineseTranslationsPreserved() throws {
        let catalog = try Self.loadCatalog()
        for (key, expected) in Self.preservedChineseSamples {
            let actual = try #require(catalog[key]?.localizations["zh-Hans"], "'\(key)' must keep its zh-Hans translation")
            #expect(actual == expected, "'\(key)' zh-Hans translation was unexpectedly changed")
        }
        // 'cask' zh values must stay as-is (they intentionally keep the English word).
        let cask = try #require(catalog["cask"])
        for language in ["zh-Hans", "zh-Hant", "zh-HK", "zh-TW"] {
            #expect(cask.localizations[language] == "Cask", "'cask' \(language) value was unexpectedly changed")
        }
    }

    @Test("Placeholder counts match across languages for format keys")
    func placeholdersConsistent() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.migratedFormatKeys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            let enCount = entry.localizations["en"]?.components(separatedBy: "%").count ?? 1
            #expect(enCount - 1 == 1, "'\(key)' en value must contain exactly one placeholder")
            for language in Self.requiredLanguages {
                guard let translated = entry.localizations[language] else { continue }
                #expect(
                    translated.components(separatedBy: "%").count - 1 == 1,
                    "'\(key)' has a placeholder count mismatch in \(language)"
                )
            }
        }
    }

    @Test("Every pluginLocalization.format call site key exists in the catalog")
    func formatCallSiteKeysExistInCatalog() throws {
        let catalog = try Self.loadCatalog()
        for source in Self.localizationCallSites() {
            for key in Self.keysReferenced(in: source) {
                #expect(catalog[key] != nil, "Key '\(key)' is used in source but missing from the catalog")
            }
        }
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
        // Tests may live flat in Tests/ or in a subdirectory: walk upward until
        // the package root's Resources/Localizable.xcstrings is found.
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

    private static func localizationCallSites() -> [String] {
        let sourcesRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests/
            .deletingLastPathComponent() // package root
            .appendingPathComponent("Sources")
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil) else { return [] }
        var files: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                files.append(text)
            }
        }
        return files
    }

    /// Extracts literal localization keys from `pluginLocalization.string("...")`
    /// and `pluginLocalization.string("...", ...)` call sites. Interpolated
    /// strings are ignored (they cannot be catalog keys); format call sites use
    /// a literal key followed by additional arguments.
    private static func keysReferenced(in source: String) -> [String] {
        var keys: Set<String> = []
        var index = source.startIndex
        let marker = "pluginLocalization.string("
        while let range = source.range(of: marker, range: index..<source.endIndex) {
            var position = range.upperBound
            // Skip leading whitespace.
            while position < source.endIndex, source[position] == " " { position = source.index(after: position) }
            if position < source.endIndex, source[position] == "\"" {
                var literal = ""
                var cursor = source.index(after: position)
                var closed = false
                while cursor < source.endIndex {
                    let ch = source[cursor]
                    if ch == "\\" { cursor = source.index(after: cursor); if cursor < source.endIndex { cursor = source.index(after: cursor) }; continue }
                    if ch == "\"" { closed = true; break }
                    literal.append(ch)
                    cursor = source.index(after: cursor)
                }
                if closed, !literal.isEmpty, !literal.contains("\\(") {
                    keys.insert(literal)
                }
            }
            index = position < source.endIndex ? source.index(after: position) : source.endIndex
        }
        return Array(keys)
    }
}

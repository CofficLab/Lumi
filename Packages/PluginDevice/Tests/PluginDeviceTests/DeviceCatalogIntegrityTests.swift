import Foundation
import Testing
@testable import PluginDevice

/// Contract for the PluginDevice localization fixes (regression net for the gate
/// findings cleared in the count-keys slice).
@Suite("PluginDevice catalog integrity")
struct DeviceCatalogIntegrityTests {
    private static let requiredLanguages = ["en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW"]

    private static let keys = ["--", "Memory %lld%% · %@ / %@"]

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

    @Test("The zero-usage placeholder resolves to the en-dash placeholder in every language")
    func placeholderEntryResolvesToDash() throws {
        let catalog = try Self.loadCatalog()
        let entry = try #require(catalog["--"], "'--' is missing from the xcstrings catalog")
        for language in Self.requiredLanguages {
            #expect(entry.localizations[language] == "--", "'--' must resolve to '--' in \(language)")
        }
    }

    @Test("Memory label placeholders match across languages")
    func memoryPlaceholdersConsistent() throws {
        let catalog = try Self.loadCatalog()
        let entry = try #require(catalog["Memory %lld%% · %@ / %@"])
        let count = entry.localizations["en"]?.components(separatedBy: "%").count ?? 1
        for language in Self.requiredLanguages {
            guard let translated = entry.localizations[language] else { continue }
            #expect(translated.components(separatedBy: "%").count - 1 == count - 1, "placeholder mismatch in \(language)")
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

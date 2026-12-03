import Foundation
import KitAgentTool
import Testing
@testable import BrowserPlugin

/// Contract for the PluginBrowser tool display-text migration (regression net
/// for the 12 localization-gate findings cleared in this slice).
///
/// Historical problems: (1) the 8 tool display-name catalog keys were Chinese
/// with Chinese `en` values, so the English UI displayed Chinese; (2) the
/// Wait/Navigate tools interpolated values into localization keys, which can
/// never resolve from a catalog; (3) the Interact tool's display lines were
/// hard-coded Chinese that bypassed localization entirely. This suite pins:
/// English source keys with en ≡ key, five-locale completeness, placeholder
/// parity, preserved Chinese wording, and display paths that return English
/// under an English preference and Chinese under a Chinese preference.
@Suite("Browser tool display localization")
@MainActor
struct BrowserToolDisplayLocalizationTests {
    private static let requiredLanguages = ["en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW"]

    /// The 8 display-name keys migrated from Chinese catalog keys.
    private static let displayNameKeys = [
        "Open web page",
        "Read page structure",
        "Find page element",
        "Read page content",
        "View current page URL",
        "Capture page screenshot",
        "Capture full-page screenshot",
        "Run page script",
    ]

    /// Format keys migrated from interpolated or hard-coded Chinese strings.
    private static let formatKeys = [
        "Wait for page %@: %@",
        "Wait for page %@",
        "Go to page: %@",
        "Go to page",
        "Go back one page",
        "Go forward one page",
        "Reload page",
        "Page navigation: %@",
        "Page interaction: %@",
        "Page %@: %@ → %@",
        "Page %@: %@",
        "Page select: %@ → %@",
        "Page key: %@",
        "Scroll page (%@)",
        "Scroll page",
        "element",
        "menu",
    ]

    /// Localized interaction action names (en source keys).
    private static let actionNameKeys = [
        "Click", "Double-click", "Fill", "Type", "Select", "Check",
        "Uncheck", "Press key", "Hover", "Scroll", "Focus",
    ]

    /// Existing Chinese wording that must be preserved.
    private static let preservedChineseSamples: [String: String] = [
        "Open web page": "打开网页",
        "Read page structure": "读取网页结构",
        "Click": "点击",
        "Scroll page": "滚动网页",
        "Wait for page %@": "等待网页%@",
        "Go to page: %@": "跳转网页：%@",
    ]

    private func makeTools() -> [any SuperAgentTool] {
        let manager = BrowserSessionManager()
        return [
            BrowserOpenTool(sessions: manager),
            BrowserSnapshotTool(sessions: manager),
            BrowserReadTool(sessions: manager),
            BrowserStatusTool(sessions: manager),
            BrowserInteractTool(sessions: manager),
            BrowserWaitTool(sessions: manager),
            BrowserScreenshotTool(sessions: manager),
            BrowserNavigateTool(sessions: manager),
            BrowserEvaluateTool(sessions: manager),
        ]
    }

    @Test("All browser tools still expose non-empty display descriptions")
    func allToolsExposeDisplayDescriptions() {
        let arguments: [String: ToolArgument] = [:]
        for tool in makeTools() {
            #expect(!tool.displayDescription(for: arguments).isEmpty, "\(tool.name) returned an empty display description")
        }
    }

    // MARK: - Catalog contract

    @Test("Migrated display-name keys are English-sourced and complete in all five languages")
    func displayNamesAreEnglishSourcedAndComplete() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.displayNameKeys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            #expect(entry.localizations["en"] == key, "'\(key)' en value must equal the key")
            let missing = Self.requiredLanguages.filter { entry.localizations[$0] == nil }
            #expect(missing.isEmpty, "'\(key)' is missing languages: \(missing.sorted().joined(separator: ", "))")
        }
    }

    @Test("Format and action keys are English-sourced and complete in all five languages")
    func formatAndActionKeysAreComplete() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.formatKeys + Self.actionNameKeys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            #expect(entry.localizations["en"] == key, "'\(key)' en value must equal the key")
            let missing = Self.requiredLanguages.filter { entry.localizations[$0] == nil }
            #expect(missing.isEmpty, "'\(key)' is missing languages: \(missing.sorted().joined(separator: ", "))")
        }
    }

    @Test("Legacy Chinese catalog keys were removed")
    func legacyChineseKeysRemoved() throws {
        let catalog = try Self.loadCatalog()
        for key in ["打开网页", "读取网页结构", "查找网页元素", "读取网页内容", "查看当前网页地址", "截取网页画面", "截取整页网页", "执行网页脚本"] {
            #expect(catalog[key] == nil, "Legacy Chinese key '\(key)' should have been migrated")
        }
    }

    @Test("Existing Chinese wording is preserved on the migrated keys")
    func chineseWordingPreserved() throws {
        let catalog = try Self.loadCatalog()
        for (key, expected) in Self.preservedChineseSamples {
            let actual = try #require(catalog[key]?.localizations["zh-Hans"], "'\(key)' must keep its zh-Hans value")
            #expect(actual == expected, "'\(key)' zh-Hans value was unexpectedly changed")
        }
    }

    @Test("Placeholder counts match across languages for format keys")
    func placeholdersConsistent() throws {
        let catalog = try Self.loadCatalog()
        for key in Self.formatKeys {
            let entry = try #require(catalog[key], "'\(key)' is missing from the xcstrings catalog")
            let count = entry.localizations["en"]?.components(separatedBy: "%").count ?? 1
            for language in Self.requiredLanguages {
                guard let translated = entry.localizations[language] else { continue }
                #expect(
                    translated.components(separatedBy: "%").count - 1 == count - 1,
                    "'\(key)' has a placeholder count mismatch in \(language)"
                )
            }
        }
    }

    // MARK: - Display-path behavior

    @Test("Display-name helpers resolve English and Chinese per explicit language preference")
    func displayNamesResolvePerLanguage() {
        #expect(BrowserToolText.displayOpen(.english) == "Open web page")
        #expect(BrowserToolText.displayOpen(.chinese) == "打开网页")
        #expect(BrowserToolText.displaySnapshot(.english) == "Read page structure")
        #expect(BrowserToolText.displayFind(.chinese) == "查找网页元素")
        #expect(BrowserToolText.displayRead(.chinese) == "读取网页内容")
        #expect(BrowserToolText.displayStatus(.chinese) == "查看当前网页地址")
        #expect(BrowserToolText.displayScreenshot(.chinese) == "截取网页画面")
        #expect(BrowserToolText.displayFullPageScreenshot(.chinese) == "截取整页网页")
        #expect(BrowserToolText.displayEvaluate(.chinese) == "执行网页脚本")
    }

    @Test("Migrated display paths compose exact English and Chinese strings")
    func compositeDisplayStringsResolvePerLanguage() {
        // Wait tool (was interpolated keys).
        #expect(BrowserToolText.text("Wait for page %@: %@", language: .chinese) == "等待网页%@：%@")
        #expect(String(format: BrowserToolText.text("Wait for page %@", language: .english), "load") == "Wait for page load")

        // Navigate tool (was interpolated keys plus a hard-coded Chinese fallback).
        #expect(BrowserToolText.text("Go to page: %@", language: .chinese) == "跳转网页：%@")
        #expect(BrowserToolText.text("Go to page", language: .chinese) == "跳转网页")
        #expect(BrowserToolText.text("Go back one page", language: .chinese) == "网页后退")
        #expect(BrowserToolText.text("Go forward one page", language: .chinese) == "网页前进")
        #expect(BrowserToolText.text("Reload page", language: .chinese) == "网页刷新")
        #expect(BrowserToolText.text("Page navigation: %@", language: .chinese) == "网页导航：%@")

        // Interact tool (was hard-coded Chinese).
        #expect(BrowserToolText.text("Page %@: %@", language: .chinese) == "网页%@：%@")
        #expect(BrowserToolText.text("Page %@: %@ → %@", language: .chinese) == "网页%@：%@ → %@")
        #expect(BrowserToolText.text("Page select: %@ → %@", language: .chinese) == "网页选择：%@ → %@")
        #expect(BrowserToolText.text("Page key: %@", language: .chinese) == "网页按键：%@")
        #expect(BrowserToolText.text("Scroll page", language: .chinese) == "滚动网页")
        #expect(BrowserToolText.text("Scroll page (%@)", language: .chinese) == "滚动网页（%@）")
        #expect(BrowserToolText.text("Page interaction: %@", language: .chinese) == "网页操作：%@")
        #expect(BrowserToolText.text("element", language: .chinese) == "元素")
        #expect(BrowserToolText.text("menu", language: .chinese) == "下拉框")

        // English composites contain no Chinese.
        let englishComposite = String(
            format: BrowserToolText.text("Page %@: %@", language: .english),
            BrowserToolText.text("Click", language: .english), "@lumi-3"
        )
        #expect(englishComposite == "Page Click: @lumi-3")

        // Chinese action names flow into the composite the same way.
        let chineseComposite = String(
            format: BrowserToolText.text("Page %@: %@", language: .chinese),
            BrowserToolText.text("Click", language: .chinese), "@lumi-3"
        )
        #expect(chineseComposite == "网页点击：@lumi-3")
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

#if canImport(XCTest)
import Foundation
import XCTest
@testable import EditorService

@MainActor
final class EditorNavigationLocalizationTests: XCTestCase {
    private let locales = [
        "en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW", "ja", "ko", "fr", "de", "es",
        "it", "pt-BR", "ru", "ar", "tr", "nl", "pl", "vi", "th", "id",
        "ca", "cs", "da", "el", "es-419", "fi", "fr-CA", "he", "hi", "hr",
        "hu", "ms", "nb", "pt-PT", "ro", "sk", "sv", "uk",
    ]

    private let navigationTitleKeys = [
        "Go Back", "Go Forward", "Go to Definition",
        "Go to Declaration", "Go to Type Definition", "Go to Implementation",
    ]

    private let navigationToastKeys = [
        "Finding definition...", "Finding declaration...",
        "Finding type definition...", "Finding implementation...",
        "No definition found", "No declaration found",
        "No type definition found", "No implementation found",
    ]

    private func stringsTable(for locale: String) throws -> [String: String] {
        let lprojPath = try XCTUnwrap(
            Bundle.module.path(forResource: locale, ofType: "lproj"),
            "\(locale).lproj missing from EditorService bundle"
        )
        let stringsPath = (lprojPath as NSString).appendingPathComponent("Localizable.strings")
        return try XCTUnwrap(
            NSDictionary(contentsOfFile: stringsPath) as? [String: String],
            "\(locale) Localizable.strings not readable"
        )
    }

    func testAllBundledLocalesContainNavigationTitlesAndToasts() throws {
        XCTAssertEqual(locales.count, 38)
        for locale in locales {
            let table = try stringsTable(for: locale)
            for key in navigationTitleKeys + navigationToastKeys {
                let value = try XCTUnwrap(table[key], "\(locale) missing \(key)")
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "\(locale) \(key) is empty"
                )
                if locale != "en" {
                    XCTAssertNotEqual(value, key, "\(locale) \(key) fell back to English key")
                }
            }
        }
    }

    func testChineseTranslationsUseExpectedTerminology() throws {
        let expectedHans = [
            "后退", "前进", "转到定义", "转到声明", "转到类型定义", "转到实现",
        ]
        let expectedHant = [
            "後退", "前進", "移至定義", "移至宣告", "移至型別定義", "移至實作",
        ]
        let hans = try stringsTable(for: "zh-Hans")
        let hant = try stringsTable(for: "zh-Hant")
        let hk = try stringsTable(for: "zh-HK")
        let tw = try stringsTable(for: "zh-TW")
        for (index, key) in navigationTitleKeys.enumerated() {
            XCTAssertEqual(hans[key], expectedHans[index], "zh-Hans \(key)")
            XCTAssertEqual(hant[key], expectedHant[index], "zh-Hant \(key)")
            XCTAssertEqual(hk[key], expectedHant[index], "zh-HK \(key)")
            XCTAssertEqual(tw[key], expectedHant[index], "zh-TW \(key)")
        }
    }

    func testDescriptorsAndShortcutCatalogUseLocalizedTitles() {
        let descriptors = EditorNavigationCommands.descriptors
        XCTAssertEqual(descriptors.count, navigationTitleKeys.count)
        for (index, descriptor) in descriptors.enumerated() {
            let key = navigationTitleKeys[index]
            let expected = String(localized: String.LocalizationValue(key), bundle: .module)
            XCTAssertFalse(descriptor.title.isEmpty)
            XCTAssertEqual(descriptor.title, expected, "descriptor \(descriptor.id)")
            if let shortcutEntry = EditorShortcutCatalog.command(id: descriptor.id) {
                XCTAssertEqual(shortcutEntry.title, expected, "shortcut entry \(descriptor.id)")
            } else {
                XCTFail("Missing shortcut catalog entry for \(descriptor.id)")
            }
        }
    }
}
#endif

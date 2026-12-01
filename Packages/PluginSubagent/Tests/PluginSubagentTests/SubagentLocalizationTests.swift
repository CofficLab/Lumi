import Foundation
import PluginSubagent
import Testing

/// 工具栏展示文案的本地化测试（#1328 Task 8）。
///
/// 胶囊依注意力变色没有文案，但弹层分区标题、当前工具与待投递数的提示
/// 会直接展示给用户；任一语言回退成英文 key 都会让界面出现混杂语言。
@Suite("Subagent 工具栏本地化")
struct SubagentToolbarLocalizationTests {
    private let keys = ["Needs attention", "Current tool", "Pending messages"]

    /// 本包 xcstrings 已补齐的语言。
    private let locales = [
        "en", "zh-Hans", "zh-Hant", "zh-HK", "zh-TW",
        "ja", "ko", "fr", "de", "es", "it", "pt-BR", "ru",
        "ar", "tr", "nl", "pl", "vi", "th", "id",
    ]

    @Test("工具栏新增文案在全部语言下均可解析，不回退为英文 key")
    func toolbarKeysResolveInAllLanguages() {
        for key in keys {
            for identifier in locales {
                let value = pluginLocalization.string(key, locale: Locale(identifier: identifier))
                #expect(!value.isEmpty, "\(key) @ \(identifier) 为空")
                if identifier != "en" {
                    #expect(value != key, "\(key) @ \(identifier) 回退为英文 key")
                }
            }
        }
    }

    @Test("工具栏新增文案在中文下返回中文文本")
    func toolbarKeysLocalizeToChinese() {
        for key in keys {
            let value = pluginLocalization.string(key, locale: Locale(identifier: "zh-Hans"))
            let hasChinese = value.range(of: "\\p{Han}", options: .regularExpression) != nil
            #expect(hasChinese, "\(key) 未本地化为中文：\(value)")
        }
    }
}

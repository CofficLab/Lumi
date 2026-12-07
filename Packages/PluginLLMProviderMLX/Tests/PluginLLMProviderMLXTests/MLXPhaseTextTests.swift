import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 阶段文案必须随包资源一起发布：漏声明 `resources` 时 `Bundle.module` 里没有
/// 编译产物，状态行会退回英文 key。
@Test func phaseTextShipsChineseTranslationsInPackageBundle() throws {
    let root = MLXPhaseText.bundle
    let path = try #require(root.path(forResource: "zh-Hans", ofType: "lproj"))
    let chinese = try #require(Bundle(path: path))

    #expect(chinese.localizedString(forKey: "Loading model…", value: nil, table: nil) == "正在加载模型…")
    #expect(chinese.localizedString(forKey: "Processing prompt…", value: nil, table: nil) == "正在处理提示词…")
}

@Test func phaseTextResolvesEveryShippedKey() {
    #expect(!MLXPhaseText.string("Loading model…").isEmpty)
    #expect(!MLXPhaseText.string("Processing prompt…").isEmpty)
}

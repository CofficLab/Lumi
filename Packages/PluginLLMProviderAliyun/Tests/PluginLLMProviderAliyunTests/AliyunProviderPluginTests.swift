import Foundation
import KernelCore
import KitUserModels
import ProviderLLMManager
import Testing
@testable import PluginLLMProviderAliyun

@MainActor
struct AliyunProviderPluginTests {

    @Test("onBoot 把 Aliyun 供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMProviderManagerProviding()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = AliyunProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 2)
        #expect(manager.provider(id: "aliyun")?.providerInfo.id == "aliyun")
        #expect(manager.provider(id: "aliyun-tokenplan")?.providerInfo.id == "aliyun-tokenplan")
        // 模型选择器靠 `UserModelListProviding` 判断供应商是否开放自定义模型编辑，
        // 两个套餐都要遵守该协议才出现编辑入口。
        #expect(manager.provider(id: "aliyun") is any UserModelListProviding)
        #expect(manager.provider(id: "aliyun-tokenplan") is any UserModelListProviding)
    }

    /// Token Plan 与 Coding Plan 是两套独立套餐，Key 必须落在不同的 Keychain
    /// 槽位。`apiKeyStorageKey` 只按 service + account 寻址，与 provider id
    /// 无关；两者共用一个槽位时，任一边保存 Key 都会静默覆盖另一边。
    @Test("CodingPlan 与 TokenPlan 的 API Key 存储槽位必须分离")
    func providersDoNotShareAPIKeySlot() throws {
        let codingPlan = AliyunProvider()
        let tokenPlan = AliyunTokenPlanProvider()

        let codingKey = codingPlan.providerInfo.apiKeyStorageKey
        let tokenKey = tokenPlan.providerInfo.apiKeyStorageKey

        #expect(!codingKey.isEmpty)
        #expect(!tokenKey.isEmpty)
        #expect(codingKey != tokenKey)
    }
}

import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 模型注册表的内存过滤。
///
/// 过滤决定了用户在选择器里**能不能看到**某个模型。边界写错的后果是双向的：
/// 过滤太松会把装不下的模型列出来，用户下载完才发现跑不动；过滤太紧会把
/// 明明能跑的模型藏起来。
@MainActor
@Suite("MLX 模型注册表过滤")
struct MLXProviderCatalogTests {

    @Test("内存不足的模型不出现在可用清单里")
    func filtersOutModelsAboveMachineMemory() {
        let available = MLXProviderCatalog.availableRegistrations(systemRAMGB: 8)
        #expect(available.allSatisfy { $0.minimumRAMGB <= 8 })
        #expect(!available.isEmpty)
    }

    @Test("恰好等于机器内存的模型仍然可见")
    func boundaryIsInclusive() {
        let available = MLXProviderCatalog.availableRegistrations(systemRAMGB: 16)
        #expect(available.contains { $0.minimumRAMGB == 16 })
        #expect(!available.contains { $0.minimumRAMGB > 16 })
    }

    @Test("内存越大可见模型越多")
    func moreMemoryShowsMoreModels() {
        let small = MLXProviderCatalog.availableRegistrations(systemRAMGB: 8).count
        let large = MLXProviderCatalog.availableRegistrations(systemRAMGB: 96).count
        #expect(large > small)
        #expect(large == MLXProviderCatalog.registrations.count)
    }

    @Test("按供应商筛选同时受内存约束")
    func providerFilterRespectsMemory() {
        let models = MLXProviderCatalog.models(for: "mlx-qwen", systemRAMGB: 8)
        #expect(models.allSatisfy { $0.providerID == "mlx-qwen" && $0.minimumRAMGB <= 8 })
    }

    @Test("未知供应商返回空列表而不是崩溃")
    func unknownProviderReturnsEmpty() {
        #expect(MLXProviderCatalog.models(for: "mlx-nonexistent", systemRAMGB: 96).isEmpty)
    }

    @Test("系列列表去重且保持注册顺序")
    func seriesAreDeduplicatedInRegistrationOrder() {
        let series = MLXProviderCatalog.availableSeries(systemRAMGB: 96)
        #expect(series == Array(NSOrderedSet(array: series)) as? [String] ?? series)
        #expect(Set(series).count == series.count)
        #expect(series.first == MLXProviderCatalog.registrations.first?.series)
    }

    @Test("内存不足时系列列表随之收缩")
    func seriesShrinkWithMemory() {
        let small = MLXProviderCatalog.availableSeries(systemRAMGB: 8)
        let large = MLXProviderCatalog.availableSeries(systemRAMGB: 96)
        #expect(small.count <= large.count)
        #expect(Set(small).isSubset(of: Set(large)))
    }

    @Test("每个模型的元数据自洽")
    func registrationsAreSelfConsistent() {
        for registration in MLXProviderCatalog.registrations {
            #expect(!registration.id.isEmpty)
            #expect(!registration.displayName.isEmpty)
            #expect(!registration.providerID.isEmpty)
            #expect(registration.minimumRAMGB > 0)
            #expect(registration.contextWindowSize > 0)
            #expect(registration.id.contains("/"), "模型 ID 必须是 owner/name 形式：\(registration.id)")
        }
    }

    @Test("模型 ID 不重复")
    func modelIDsAreUnique() {
        let ids = MLXProviderCatalog.registrations.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test("声明了体积的模型体积为正")
    func declaredSizesArePositive() {
        for registration in MLXProviderCatalog.registrations {
            if let size = registration.downloadSizeBytes {
                #expect(size > 0, "\(registration.id) 的体积应为正")
            }
        }
    }
}

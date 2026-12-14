import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 空闲自动卸载的判定。
///
/// 本地模型没有界面入口可以释放，空闲卸载是唯一不改动跨包契约的闭环方案。
/// 判定写错的后果很直接：过早卸载会让每次追问都重新加载几十秒的模型，
/// 过晚（或永不）卸载则会让大模型一直挤占统一内存，拖慢整台机器。
@Suite("MLX 空闲卸载策略")
struct MLXIdleUnloadPolicyTests {

    @Test("空闲超过阈值后卸载")
    func unloadsAfterTimeout() {
        #expect(MLXIdleUnloadPolicy.shouldUnload(
            idleSeconds: MLXIdleUnloadPolicy.idleTimeout,
            isBusy: false
        ))
    }

    @Test("刚好达到阈值时卸载")
    func boundaryUnloads() {
        #expect(MLXIdleUnloadPolicy.shouldUnload(
            idleSeconds: MLXIdleUnloadPolicy.idleTimeout + 0.001,
            isBusy: false
        ))
    }

    @Test("空闲不足阈值时保持驻留")
    func keepsModelBeforeTimeout() {
        #expect(!MLXIdleUnloadPolicy.shouldUnload(
            idleSeconds: MLXIdleUnloadPolicy.idleTimeout - 1,
            isBusy: false
        ))
    }

    @Test("有回合正在生成时绝不卸载")
    func neverUnloadsWhileBusy() {
        #expect(!MLXIdleUnloadPolicy.shouldUnload(
            idleSeconds: MLXIdleUnloadPolicy.idleTimeout * 10,
            isBusy: true
        ))
    }

    @Test("刚结束生成时保持驻留，承接追问")
    func keepsModelRightAfterGeneration() {
        #expect(!MLXIdleUnloadPolicy.shouldUnload(idleSeconds: 0, isBusy: false))
    }

    @Test("阈值为正，避免加载后立刻卸载")
    func timeoutIsPositive() {
        #expect(MLXIdleUnloadPolicy.idleTimeout > 0)
    }
}

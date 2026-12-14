import Foundation

/// 模型空闲释放策略。
///
/// 本地模型加载后权重与 KV 缓存一直驻留统一内存，没有界面入口能让用户
/// 主动释放；模型越大，其它 App 被挤占得越明显。空闲一段时间后自动卸载
/// 是唯一不需要改动跨包契约的闭环方案：用户不用记着去点「释放」，
/// 也不用为了腾内存重启 App。
enum MLXIdleUnloadPolicy {
    /// 空闲多久后释放模型。
    ///
    /// 权衡：卸载后下次发送要重新加载，大模型可能需要几十秒。10 分钟足以
    /// 覆盖「读完回答、想一想、再追问」的节奏，又不会让模型整天占着内存。
    static let idleTimeout: TimeInterval = 600

    /// - Parameters:
    ///   - idleSeconds: 距离上一次生成结束过去了多久。
    ///   - isBusy: 是否有回合正在生成。
    static func shouldUnload(idleSeconds: TimeInterval, isBusy: Bool) -> Bool {
        guard !isBusy else { return false }
        return idleSeconds >= idleTimeout
    }
}

import AppKit
import Combine
import Foundation

@MainActor
final class NativeControlCoordinator: ObservableObject {
    enum Phase: Equatable { case idle, permission, preparing, running, paused }
    static let shared = NativeControlCoordinator()

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var applicationName = ""
    @Published private(set) var reason = ""
    @Published private(set) var progress = ""
    private(set) var session: NativeControlSession?
    private var monitor: NativeInputMonitor?
    private var banner: NativeControlBannerController?
    private var pointerShield: NativeControlPointerShield?
    private var approved = false
    private var resumed = false
    private var stopped = false
    private let authorization: ComputerUseAuthorizationStore
    private let presentsUI: Bool
    private var bundleID = ""
    private var queue: [UUID] = []

    init(authorization: ComputerUseAuthorizationStore = .shared, presentsUI: Bool = true) {
        self.authorization = authorization
        self.presentsUI = presentsUI
    }

    var blocksLumi: Bool { phase == .preparing || phase == .running }
    var isBusy: Bool { session != nil }

    /// 等待桌面控制空闲后获取独占租约。
    ///
    /// - Parameter unattended: 自主会话（A3）。原生控制不再等待用户点
    ///   「允许」——那会让自主模式名存实亡。但「停止」的通道保持可用：
    ///   用户随时可以中断正在进行的操作。
    func acquireWhenAvailable(
        application: String,
        bundleID: String,
        reason: String,
        unattended: Bool = false
    ) async throws -> NativeControlSession {
        let ticket = UUID()
        queue.append(ticket)
        defer { queue.removeAll { $0 == ticket } }
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while isBusy || queue.first != ticket {
            try Task.checkCancellation()
            if .now >= deadline { throw ComputerUseError.invalidArguments("Desktop control is busy. Observe again after the current operation finishes.") }
            try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        return try acquire(
            application: application,
            bundleID: bundleID,
            reason: reason,
            unattended: unattended
        )
    }

    /// A real lease is held across awaits. Actor isolation alone is reentrant.
    ///
    /// - Parameter unattended: 自主会话（A3）。原生控制不再等待用户点
    ///   「允许」——那会让自主模式名存实亡。但「停止」的通道保持可用：
    ///   用户随时可以中断正在进行的操作。
    func acquire(
        application: String,
        bundleID: String,
        reason: String,
        unattended: Bool = false
    ) throws -> NativeControlSession {
        guard session == nil else {
            throw ComputerUseError.invalidArguments("Another computer operation is active or awaiting the user. Wait; do not retry through shell commands.")
        }
        let session = NativeControlSession()
        self.session = session
        applicationName = application
        self.bundleID = bundleID
        self.reason = String(reason.prefix(180))
        progress = ""
        approved = unattended || authorization.isNativeAllowed(bundleID)
        resumed = false
        stopped = false
        phase = approved ? .preparing : .permission
        if presentsUI {
            let banner = NativeControlBannerController(state: self)
            self.banner = banner
            banner.show()
        }
        return session
    }

    func prepare(_ session: NativeControlSession) async throws {
        let permissionDeadline = ContinuousClock.now.advanced(by: .seconds(120))
        while !approved {
            try validateOwner(session)
            if .now >= permissionDeadline { throw NativeControlInterruption.timedOut }
            try await Task.sleep(for: .milliseconds(100))
        }
        try validateOwner(session)
        phase = .preparing
        // Start monitoring after consent: the consent click must not pause itself.
        try await Task.sleep(for: .milliseconds(250))
        try validateOwner(session)
        if presentsUI {
            let monitor = NativeInputMonitor(session: session)
            try monitor.start()
            self.monitor = monitor
        }
        for remaining in stride(from: 20, through: 1, by: -1) {
            try validateOwner(session)
            progress = computerUseText("Starting in {seconds} seconds", ["seconds": String((remaining + 9) / 10)])
            try await Task.sleep(for: .milliseconds(100))
        }
        try validateOwner(session)
        if presentsUI {
            let shield = NativeControlPointerShield(state: self, session: session) { [weak self] in self?.stop() }
            try shield.start()
            pointerShield = shield
        }
        session.start()
        phase = .running
    }

    func updateProgress(_ text: String) { progress = text }
    func avoidBanner(at point: CGPoint) { banner?.avoid(point) }

    func validateOwner(_ session: NativeControlSession) throws {
        guard self.session === session, !stopped else { throw NativeControlInterruption.stopped }
        try session.check()
    }

    /// 当前租约是否已获授权——与 `acquire` 的 `approved` 语义一致。
    ///
    /// 自主会话（A3）的授权只存在于内存租约（`unattended`），不写入持久白名单；
    /// 原生输入前的校验必须复用同一判定，否则 A3 会被一个它从未产生过的持久授权
    /// 挡下，第一个动作就 `.stopped`（#826）。「停止」会 interrupt 会话并置 `stopped`，
    /// 系统权限收回由调用方的 `hasAccessibilityPermission` 兜底，二者仍能立即中断输入。
    func isApproved(_ session: NativeControlSession) -> Bool {
        self.session === session && approved && !stopped
    }

    /// Continue releases the paused job with a re-observe result. Never replay a
    /// saved batch against a window the user may have changed in the meantime.
    func waitForUserAfterInterruption(_ session: NativeControlSession) async throws {
        pointerShield?.stop()
        pointerShield = nil
        monitor?.stop()
        monitor = nil
        phase = .paused
        progress = computerUseText("You can use your computer.")
        let deadline = ContinuousClock.now.advanced(by: .seconds(300))
        while !resumed {
            try Task.checkCancellation()
            guard self.session === session, !stopped else { throw NativeControlInterruption.stopped }
            if .now >= deadline { throw NativeControlInterruption.timedOut }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ComputerUseError.invalidArguments("The user resumed. Previous actions were interrupted and may have partially completed. Call accessibility_observe and computer_observe again; verify current state before issuing new actions.")
    }

    func allow() {
        guard phase == .permission else { return }
        authorization.setNativeAllowed(true, bundleIdentifier: bundleID)
        approved = true
    }

    func resume() { if phase == .paused { resumed = true } }

    func stop() {
        // An explicit Stop revokes the remembered permission. A model retry must
        // not silently start another batch after the user has stopped this one.
        authorization.revokeNative(bundleID)
        cleanup()
    }

    private func cleanup() {
        stopped = true
        session?.interrupt(.stopped)
        pointerShield?.stop()
        pointerShield = nil
        monitor?.stop()
        monitor = nil
        phase = .idle
        banner?.close()
        banner = nil
    }

    func release(_ session: NativeControlSession) {
        guard self.session === session else { return }
        cleanup()
        self.session = nil
    }

    func shutdown() {
        cleanup()
        session = nil
    }
}

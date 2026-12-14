import AppKit
import CoreGraphics
import SwiftUI

/// 遮罩期间对一条鼠标事件的处置。
enum NativeControlPointerDecision: Equatable {
    /// 放行：Lumi 自己合成的事件必须原样抵达目标应用。
    case passThrough
    /// 吞掉：用户的鼠标事件不进入系统，光标与目标应用都不受影响。
    case swallow
    /// 吞掉并停止：用户点了遮罩上的停止按钮。
    case cancel
}

/// 遮罩期间的鼠标事件判定。
///
/// 判定必须是纯函数：拦截发生在 event tap 回调里，
/// 那里既不能等待主 actor，也不该依赖窗口状态。
enum NativeControlPointerPolicy {
    /// 被拦截的鼠标事件类型。
    ///
    /// 键盘事件**故意不在列表里**：鼠标被锁死时 ⌘⇧Esc 与强制退出是仅剩的逃生通道，
    /// 拦下键盘会把用户困在桌面上。
    static let blockedEventTypes: [CGEventType] = [
        .mouseMoved,
        .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        .scrollWheel
    ]

    static func decide(
        isOwnEvent: Bool,
        type: CGEventType,
        location: CGPoint,
        cancelRects: [CGRect]
    ) -> NativeControlPointerDecision {
        guard !isOwnEvent else { return .passThrough }
        guard type == .leftMouseDown else { return .swallow }
        return cancelRects.contains { $0.contains(location) } ? .cancel : .swallow
    }
}

/// 整屏遮罩的几何。
///
/// 视图与 event tap 必须用同一套常量：命中判定发生在 tap 里，
/// 而按钮是画在遮罩上的，两边一旦漂移，用户点到的就不是按钮。
enum NativeControlPointerShieldGeometry {
    static let cardSize = CGSize(width: 380, height: 196)
    static let stopButtonSize = CGSize(width: 200, height: 44)
    static let stopButtonBottomInset: CGFloat = 24

    /// 卡片在屏幕本地坐标（左上原点、y 向下）里的矩形。
    static func cardRect(inScreenSize size: CGSize) -> CGRect {
        CGRect(
            x: (size.width - cardSize.width) / 2,
            y: (size.height - cardSize.height) / 2,
            width: cardSize.width,
            height: cardSize.height
        )
    }

    /// 停止按钮在屏幕本地坐标里的矩形。
    static func stopButtonRect(inScreenSize size: CGSize) -> CGRect {
        let card = cardRect(inScreenSize: size)
        return CGRect(
            x: card.minX + (cardSize.width - stopButtonSize.width) / 2,
            y: card.maxY - stopButtonBottomInset - stopButtonSize.height,
            width: stopButtonSize.width,
            height: stopButtonSize.height
        )
    }

    /// 停止按钮在 Quartz 桌面坐标里的矩形——event tap 拿到的事件坐标就是这个坐标系。
    ///
    /// - Returns: 没有任何屏幕时返回 `nil`。
    static func stopButtonQuartzRect(screenFrame: CGRect, screenFrames: [CGRect]) -> CGRect? {
        guard let desktopTop = screenFrames.map(\.maxY).max() else { return nil }
        let local = stopButtonRect(inScreenSize: screenFrame.size)
        let appKitMinY = screenFrame.maxY - local.maxY
        return CGRect(
            x: screenFrame.minX + local.minX,
            y: desktopTop - (appKitMinY + local.height),
            width: local.width,
            height: local.height
        )
    }
}

/// 遮罩面板。
///
/// - Important: `ignoresMouseEvents` 不能关。Lumi 的合成点击要原样落到目标应用上，
///   遮罩只做视觉提示；用户点击的命中判定完全在 event tap 里完成。
final class NativeControlPointerShieldPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        ignoresMouseEvents = true
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct NativeControlPointerShieldView: View {
    @ObservedObject var state: NativeControlCoordinator
    let screenSize: CGSize

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
            card
            stopButton
        }
        .frame(width: screenSize.width, height: screenSize.height)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(
                computerUseText("Lumi is operating {app}", ["app": state.applicationName]),
                systemImage: "cursorarrow.motionlines"
            )
            .font(.headline)
            if !state.reason.isEmpty {
                Text(state.reason).font(.callout).lineLimit(2)
            }
            if !state.progress.isEmpty {
                Text(state.progress).font(.callout).foregroundStyle(.secondary)
            }
            Text(computerUseText("Your mouse is locked while Lumi operates. Press ⌘⇧Esc or click Stop Operation to cancel."))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: NativeControlPointerShieldGeometry.cardSize.width,
               height: NativeControlPointerShieldGeometry.cardSize.height,
               alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .position(x: screenSize.width / 2, y: screenSize.height / 2)
    }

    private var stopButton: some View {
        let rect = NativeControlPointerShieldGeometry.stopButtonRect(inScreenSize: screenSize)
        return Text(computerUseText("Stop Operation"))
            .font(.headline)
            .foregroundStyle(.white)
            .frame(width: rect.width, height: rect.height)
            .background(Capsule().fill(Color.red))
            .position(x: rect.midX, y: rect.midY)
    }
}

/// event tap 回调里唯一可安全访问的状态。
///
/// 回调运行在主 runloop 上，但拿不到主 actor 隔离的保证，
/// 因此这里只放 `Sendable` 值与线程安全的会话租约。
private final class NativeControlPointerShieldContext: @unchecked Sendable {
    let session: NativeControlSession
    let cancelRects: [CGRect]
    private let onCancel: @MainActor @Sendable () -> Void

    init(session: NativeControlSession, cancelRects: [CGRect], onCancel: @escaping @MainActor @Sendable () -> Void) {
        self.session = session
        self.cancelRects = cancelRects
        self.onCancel = onCancel
    }

    /// 停止必须等回调返回后再做：在 event tap 回调里销毁自己的 tap 不安全。
    func requestCancel() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onCancel() } }
    }
}

/// 原生输入期间的整屏遮罩：锁住用户鼠标，并在遮罩上提供取消入口。
///
/// 拦截只针对**真实用户**的鼠标事件：Lumi 自己合成的事件带标记，一律放行，
/// 否则 Lumi 会把自己锁在门外。键盘不拦，⌘⇧Esc 与强制退出始终可用。
@MainActor
final class NativeControlPointerShield {
    private weak var state: NativeControlCoordinator?
    private let session: NativeControlSession
    private let onCancel: @MainActor @Sendable () -> Void
    private var panels: [NativeControlPointerShieldPanel] = []
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var context: NativeControlPointerShieldContext?

    init(state: NativeControlCoordinator, session: NativeControlSession, onCancel: @escaping @MainActor @Sendable () -> Void) {
        self.state = state
        self.session = session
        self.onCancel = onCancel
    }

    /// 显示遮罩并开始拦截用户鼠标。
    ///
    /// - Throws: 无法创建 event tap 时抛出——拦不住鼠标就不该接管桌面。
    func start() throws {
        guard let state else { return }
        let screens = NSScreen.screens
        let frames = screens.map(\.frame)
        guard !frames.isEmpty else { return }

        for screen in screens {
            let panel = NativeControlPointerShieldPanel(
                contentRect: NSRect(origin: .zero, size: screen.frame.size)
            )
            panel.contentView = NSHostingView(
                rootView: NativeControlPointerShieldView(state: state, screenSize: screen.frame.size)
            )
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }

        do {
            try startTap(cancelRects: screens.compactMap {
                NativeControlPointerShieldGeometry.stopButtonQuartzRect(screenFrame: $0.frame, screenFrames: frames)
            })
        } catch {
            stop()
            throw error
        }
    }

    /// 立刻放行用户鼠标并撤掉遮罩。
    ///
    /// 暂停、停止、正常结束、超时都必须走这里：遮罩多留一刻，用户就多一刻动不了鼠标。
    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        context = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private func startTap(cancelRects: [CGRect]) throws {
        let context = NativeControlPointerShieldContext(session: session, cancelRects: cancelRects, onCancel: onCancel)
        let mask = NativeControlPointerPolicy.blockedEventTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, pointer in
            guard let pointer else { return Unmanaged.passUnretained(event) }
            let context = Unmanaged<NativeControlPointerShieldContext>.fromOpaque(pointer).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                // 拦截失效意味着用户鼠标恢复而 Lumi 仍在注入：立刻放弃桌面。
                context.session.interrupt(.stopped)
                context.requestCancel()
                return Unmanaged.passUnretained(event)
            }
            switch NativeControlPointerPolicy.decide(
                isOwnEvent: NativeControlSession.isOwnEvent(event),
                type: type,
                location: event.location,
                cancelRects: context.cancelRects
            ) {
            case .passThrough: return Unmanaged.passUnretained(event)
            case .swallow: return nil
            case .cancel:
                context.requestCancel()
                return nil
            }
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(context).toOpaque()
        ) else {
            throw ComputerUseError.invalidArguments(
                "Unable to lock the pointer. Enable Accessibility for Lumi before native control."
            )
        }
        self.context = context
        self.tap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }
}

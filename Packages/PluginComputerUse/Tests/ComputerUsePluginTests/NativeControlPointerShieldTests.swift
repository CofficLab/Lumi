import AppKit
import CoreGraphics
import Testing
@testable import ComputerUsePlugin

@Test func pointerPolicyPassesLumiOwnEvents() {
    let rect = CGRect(x: 700, y: 480, width: 200, height: 44)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: true,
        type: .leftMouseDown,
        location: CGPoint(x: 800, y: 500),
        cancelRects: [rect]
    ) == .passThrough)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: true,
        type: .mouseMoved,
        location: CGPoint(x: 10, y: 10),
        cancelRects: []
    ) == .passThrough)
}

@Test func pointerPolicySwallowsUserMouseOutsideStopButton() {
    let rect = CGRect(x: 700, y: 480, width: 200, height: 44)
    for type in NativeControlPointerPolicy.blockedEventTypes {
        #expect(NativeControlPointerPolicy.decide(
            isOwnEvent: false,
            type: type,
            location: CGPoint(x: 10, y: 10),
            cancelRects: [rect]
        ) == .swallow)
    }
}

@Test func pointerPolicyCancelsOnlyOnLeftClickInsideStopButton() {
    let rect = CGRect(x: 700, y: 480, width: 200, height: 44)
    let inside = CGPoint(x: 800, y: 500)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: false,
        type: .leftMouseDown,
        location: inside,
        cancelRects: [rect]
    ) == .cancel)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: false,
        type: .rightMouseDown,
        location: inside,
        cancelRects: [rect]
    ) == .swallow)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: false,
        type: .leftMouseUp,
        location: inside,
        cancelRects: [rect]
    ) == .swallow)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: false,
        type: .leftMouseDown,
        location: CGPoint(x: 699, y: 500),
        cancelRects: [rect]
    ) == .swallow)
    #expect(NativeControlPointerPolicy.decide(
        isOwnEvent: false,
        type: .leftMouseDown,
        location: inside,
        cancelRects: []
    ) == .swallow)
}

@Test func pointerBlockerNeverInterceptsKeyboard() {
    let blocked = NativeControlPointerPolicy.blockedEventTypes
    #expect(!blocked.contains(.keyDown))
    #expect(!blocked.contains(.keyUp))
    #expect(!blocked.contains(.flagsChanged))
    #expect(blocked.contains(.mouseMoved))
    #expect(blocked.contains(.leftMouseDown))
    #expect(blocked.contains(.scrollWheel))
}

@Test func stopButtonSitsInsideCenteredCard() {
    let size = CGSize(width: 1600, height: 900)
    let card = NativeControlPointerShieldGeometry.cardRect(inScreenSize: size)
    let button = NativeControlPointerShieldGeometry.stopButtonRect(inScreenSize: size)
    #expect(card.midX == size.width / 2)
    #expect(card.midY == size.height / 2)
    #expect(card.contains(button))
    #expect(button.width == NativeControlPointerShieldGeometry.stopButtonSize.width)
    #expect(button.height == NativeControlPointerShieldGeometry.stopButtonSize.height)
}

@Test func stopButtonQuartzRectUsesDesktopTop() throws {
    let main = CGRect(x: 0, y: 0, width: 1600, height: 900)
    let above = CGRect(x: 0, y: 900, width: 1600, height: 900)
    let frames = [main, above]
    let mainButton = try #require(
        NativeControlPointerShieldGeometry.stopButtonQuartzRect(screenFrame: main, screenFrames: frames)
    )
    let aboveButton = try #require(
        NativeControlPointerShieldGeometry.stopButtonQuartzRect(screenFrame: above, screenFrames: frames)
    )
    // 主屏顶边在 Quartz 里位于桌面顶部下方 900，按钮落在屏幕顶边向下 480 处。
    #expect(mainButton.minY == 1380)
    #expect(aboveButton.minY == 480)
    #expect(mainButton.minX == 700)
    #expect(aboveButton.minX == 700)
    #expect(mainButton.height == NativeControlPointerShieldGeometry.stopButtonSize.height)
}

@MainActor
@Test func pointerShieldPanelIgnoresMouseAndFocus() {
    let panel = NativeControlPointerShieldPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100))
    #expect(panel.ignoresMouseEvents)
    #expect(!panel.canBecomeKey)
    #expect(!panel.canBecomeMain)
    #expect(panel.level == .screenSaver)
}

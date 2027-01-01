#if canImport(XCTest)
import EditorSource
import Foundation
import XCTest
@testable import EditorService

/// 可重复打开的门闩：支持多等待者、重复 release 幂等、先 signalEntered 后 wait 不丢失。
actor NavigationTestLatch {
    private var entered = false
    private var isReleased = false
    private var enterWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func signalEntered() {
        guard !entered else { return }
        entered = true
        let waiters = enterWaiters
        enterWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    func waitUntilEntered() async {
        if entered { return }
        await withCheckedContinuation { enterWaiters.append($0) }
    }

    func release() {
        guard !isReleased else { return }
        isReleased = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    func waitUntilReleased() async {
        if isReleased { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }
}

@MainActor
func waitUntilNavigationCondition(
    timeoutNanoseconds: UInt64 = 3_000_000_000,
    intervalNanoseconds: UInt64 = 10_000_000,
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = DispatchTime.now().uptimeNanoseconds &+ timeoutNanoseconds
    while DispatchTime.now().uptimeNanoseconds < deadline {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: intervalNanoseconds)
    }
    return condition()
}

@MainActor
func caretOffsetInState(_ state: EditorState) -> Int? {
    guard let text = state.content?.string,
          let first = state.editorState.cursorPositions?.first,
          let range = CursorPosition.resolvedNSRange(for: first, in: text) else {
        return nil
    }
    return range.location
}

@MainActor
func cursorPosition(atOffset offset: Int, in text: String) -> CursorPosition {
    CursorPosition.resolvedCursorPosition(
        CursorPosition(range: NSRange(location: offset, length: 0)),
        in: text
    ) ?? CursorPosition(range: NSRange(location: offset, length: 0))
}

@MainActor
private func makeNavigationState(
    text: String,
    url: URL,
    pollNanoseconds: UInt64 = 5_000_000,
    settleNanoseconds: UInt64 = 10_000_000,
    timeoutNanoseconds: UInt64 = 2_000_000_000
) -> EditorState {
    let state = EditorState(editorExtensions: EditorExtensionRegistry())
    state.locationNavigationCoordinator.pollIntervalNanoseconds = pollNanoseconds
    state.locationNavigationCoordinator.settleDelayNanoseconds = settleNanoseconds
    state.locationNavigationCoordinator.loadTimeoutNanoseconds = timeoutNanoseconds
    state.completeFileLoadForTesting(url: url, text: text)
    state.navigateToCursorPositions([cursorPosition(atOffset: 0, in: text)])
    return state
}

@MainActor
final class EditorLocationHistoryTests: XCTestCase {
    private func entry(_ urlString: String?, line: Int, column: Int, location: Int = 0) -> EditorLocationHistory.Entry {
        let url = urlString.map { URL(fileURLWithPath: $0) }
        let position = CursorPosition(
            range: NSRange(location: location, length: 0),
            start: .init(line: line, column: column),
            end: nil
        )
        return EditorLocationHistory.Entry(url: url, position: position)
    }

    func testEntryEqualityUsesLineColumnWhenResolvedAndFallsBackToRange() {
        let a1 = entry("/tmp/a.swift", line: 2, column: 3, location: 10)
        let a1ShiftedRange = entry("/tmp/a.swift", line: 2, column: 3, location: 999)
        let a2 = entry("/tmp/a.swift", line: 2, column: 4, location: 10)
        XCTAssertEqual(a1, a1ShiftedRange)
        XCTAssertNotEqual(a1, a2)

        let unresolved1 = EditorLocationHistory.Entry(
            url: URL(fileURLWithPath: "/tmp/a.swift"),
            position: CursorPosition(range: NSRange(location: 42, length: 0))
        )
        let unresolved2 = EditorLocationHistory.Entry(
            url: URL(fileURLWithPath: "/tmp/a.swift"),
            position: CursorPosition(range: NSRange(location: 42, length: 0))
        )
        let unresolved3 = EditorLocationHistory.Entry(
            url: URL(fileURLWithPath: "/tmp/a.swift"),
            position: CursorPosition(range: NSRange(location: 43, length: 0))
        )
        XCTAssertEqual(unresolved1, unresolved2)
        XCTAssertNotEqual(unresolved1, unresolved3)
    }

    func testRecordDeduplicatesConsecutiveOriginsAndUpdatesFlags() {
        let history = EditorLocationHistory()
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        history.record(origin: entry("/tmp/a.swift", line: 1, column: 1))
        XCTAssertTrue(history.canGoBack)
        XCTAssertFalse(history.canGoForward)

        history.record(origin: entry("/tmp/a.swift", line: 1, column: 1))
        XCTAssertEqual(history.backStackEntriesForTesting.count, 1)

        history.record(origin: entry("/tmp/a.swift", line: 3, column: 2))
        XCTAssertEqual(history.backStackEntriesForTesting.count, 2)
    }

    func testGoBackGoForwardAndNewRecordClearsForwardStack() {
        let history = EditorLocationHistory()
        let a = entry("/tmp/a.swift", line: 1, column: 1)
        let b = entry("/tmp/b.swift", line: 2, column: 1)
        let c = entry("/tmp/c.swift", line: 3, column: 1)
        history.record(origin: a)
        history.record(origin: b)

        let backTarget = history.goBack(current: c)
        XCTAssertEqual(backTarget, b)
        XCTAssertTrue(history.canGoForward)
        XCTAssertTrue(history.canGoBack)

        let forwardTarget = history.goForward(current: b)
        XCTAssertEqual(forwardTarget, c)
        XCTAssertFalse(history.canGoForward)

        _ = history.goBack(current: c)
        XCTAssertTrue(history.canGoForward)
        history.record(origin: entry("/tmp/d.swift", line: 4, column: 1))
        XCTAssertFalse(history.canGoForward)
        XCTAssertNil(history.goForward(current: c))
    }

    func testCapacityTrimAndClear() {
        let history = EditorLocationHistory(capacity: 3)
        for index in 0..<6 {
            history.record(origin: entry("/tmp/f.swift", line: index + 1, column: 1))
        }
        XCTAssertEqual(history.backStackEntriesForTesting.count, 3)
        XCTAssertEqual(history.backStackEntriesForTesting.first?.position.start.line, 4)

        history.clear()
        XCTAssertFalse(history.canGoBack)
        XCTAssertFalse(history.canGoForward)
        XCTAssertTrue(history.backStackEntriesForTesting.isEmpty)
        XCTAssertTrue(history.forwardStackEntriesForTesting.isEmpty)
    }
}

@MainActor
final class EditorLocationNavigationCoordinatorTests: XCTestCase {
    private func makeTempDirectoryAndURLs(count: Int) throws -> (URL, [URL]) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EditorLocationNavigationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let urls = (0..<count).map { dir.appendingPathComponent("File\($0).swift") }
        return (dir, urls)
    }

    func testSameFileJumpPlacesCaretAndSupportsBackForward() async {
        let url = URL(fileURLWithPath: "/tmp/SameFile.swift")
        let text = "let alpha = 1\nlet beta = 2\nlet gamma = 3\n"
        let state = makeNavigationState(text: text, url: url)
        let originOffset = 4
        let targetOffset = (text as NSString).range(of: "gamma").location
        state.navigateToCursorPositions([cursorPosition(atOffset: originOffset, in: text)])

        let jumped = await state.jumpToLocationAsync(url: nil, position: cursorPosition(atOffset: targetOffset, in: text))
        XCTAssertTrue(jumped)
        XCTAssertEqual(caretOffsetInState(state), targetOffset)
        XCTAssertTrue(state.locationHistory.canGoBack)
        XCTAssertFalse(state.locationHistory.canGoForward)

        await state.goBackInEditorNavigationAsync()
        XCTAssertEqual(caretOffsetInState(state), originOffset)
        XCTAssertTrue(state.locationHistory.canGoForward)

        await state.goForwardInEditorNavigationAsync()
        XCTAssertEqual(caretOffsetInState(state), targetOffset)
        XCTAssertTrue(state.locationHistory.canGoBack)
    }

    func testSameFileJumpResolvesLineAndColumnPosition() async {
        let url = URL(fileURLWithPath: "/tmp/LineColumn.swift")
        let text = "alpha\nbeta\ngamma\n"
        let state = makeNavigationState(text: text, url: url)

        let jumped = await state.jumpToLocationAsync(url: url, position: CursorPosition(line: 3, column: 3))
        XCTAssertTrue(jumped)
        // line 3 starts at offset 11; column 3 (1-indexed) -> offset 13
        XCTAssertEqual(caretOffsetInState(state), 13)
        XCTAssertEqual(state.cursorLine, 3)
        XCTAssertEqual(state.cursorColumn, 3)
    }

    func testCrossFileJumpBackAndForwardInvokesOpenHandlers() async {
        let urlA = URL(fileURLWithPath: "/tmp/NavA.swift")
        let urlB = URL(fileURLWithPath: "/tmp/NavB.swift")
        let textA = "func aOrigin() {}\nlet aMarker = 1\n"
        let textB = "func bTarget() {}\nlet bMarker = 2\n"
        let state = makeNavigationState(text: textA, url: urlA)
        let originOffset = 5
        state.navigateToCursorPositions([cursorPosition(atOffset: originOffset, in: textA)])

        var externalOpened: [URL] = []
        var internalOpened: [URL] = []
        state.openExternalFileHandler = { externalOpened.append($0) }
        state.internalLocationFileOpener = { target in
            internalOpened.append(target)
            let loadedText = target.standardizedFileURL == urlB.standardizedFileURL ? textB : textA
            state.completeFileLoadForTesting(url: target, text: loadedText)
        }

        let targetOffsetB = (textB as NSString).range(of: "bTarget").location
        let jumped = await state.jumpToLocationAsync(url: urlB, position: cursorPosition(atOffset: targetOffsetB, in: textB))
        XCTAssertTrue(jumped)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlB.standardizedFileURL)
        XCTAssertEqual(caretOffsetInState(state), targetOffsetB)
        XCTAssertEqual(externalOpened.map(\.standardizedFileURL), [urlB.standardizedFileURL])
        XCTAssertEqual(internalOpened.map(\.standardizedFileURL), [urlB.standardizedFileURL])
        XCTAssertTrue(state.locationHistory.canGoBack)

        await state.goBackInEditorNavigationAsync()
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlA.standardizedFileURL)
        XCTAssertEqual(state.content?.string, textA)
        XCTAssertEqual(caretOffsetInState(state), originOffset)

        await state.goForwardInEditorNavigationAsync()
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlB.standardizedFileURL)
        XCTAssertEqual(caretOffsetInState(state), targetOffsetB)
    }

    func testCrossFileJumpUsesRealDiskLoadFileFallbackAndReturns() async throws {
        let (dir, urls) = try makeTempDirectoryAndURLs(count: 2)
        defer { try? FileManager.default.removeItem(at: dir) }
        let urlA = urls[0]
        let urlB = urls[1]
        let textA = "let originToken = 42\nlet tailA = 1\n"
        let textB = "struct TargetType {}\nfunc destinationFunction() {}\n"
        try textA.write(to: urlA, atomically: true, encoding: .utf8)
        try textB.write(to: urlB, atomically: true, encoding: .utf8)

        let state = makeNavigationState(text: textA, url: urlA, pollNanoseconds: 10_000_000, settleNanoseconds: 30_000_000)
        XCTAssertNil(state.internalLocationFileOpener)
        let originOffset = 4
        state.navigateToCursorPositions([cursorPosition(atOffset: originOffset, in: textA)])

        let expectedOffset = (textB as NSString).range(of: "destinationFunction").location
        let jumped = await state.jumpToLocationAsync(
            url: urlB,
            position: CursorPosition(line: 2, column: 6)
        )
        XCTAssertTrue(jumped)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlB.standardizedFileURL)
        XCTAssertEqual(caretOffsetInState(state), expectedOffset)

        await state.goBackInEditorNavigationAsync()
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlA.standardizedFileURL)
        XCTAssertEqual(state.content?.string, textA)
        XCTAssertEqual(caretOffsetInState(state), originOffset)
    }

    func testNonFileURLRoutesToExternalOpenerWithoutTouchingHistoryOrCursor() async {
        let fileURL = URL(fileURLWithPath: "/tmp/NonFileSource.swift")
        let text = "let alpha = 1\n"
        let state = makeNavigationState(text: text, url: fileURL)
        state.navigateToCursorPositions([cursorPosition(atOffset: 4, in: text)])

        var openedExternal: [URL] = []
        state.locationNavigationCoordinator.openExternalURLHandler = { openedExternal.append($0) }
        let httpsURL = URL(string: "https://github.com/example/repo")!

        let jumped = await state.jumpToLocationAsync(url: httpsURL, position: CursorPosition(line: 1, column: 1))
        XCTAssertTrue(jumped)
        XCTAssertEqual(openedExternal, [httpsURL])
        XCTAssertFalse(state.locationHistory.canGoBack)
        XCTAssertEqual(caretOffsetInState(state), 4)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, fileURL.standardizedFileURL)
    }

    func testJumpTimeoutReturnsFalseAndPreservesCaret() async {
        let urlA = URL(fileURLWithPath: "/tmp/TimeoutA.swift")
        let urlB = URL(fileURLWithPath: "/tmp/TimeoutB.swift")
        let textA = "let keepMe = 1\n"
        let state = makeNavigationState(text: textA, url: urlA, timeoutNanoseconds: 80_000_000)
        state.navigateToCursorPositions([cursorPosition(atOffset: 4, in: textA)])

        var requested: [URL] = []
        state.internalLocationFileOpener = { requested.append($0) } // never completes load

        let jumped = await state.jumpToLocationAsync(url: urlB, position: CursorPosition(line: 1, column: 2))
        XCTAssertFalse(jumped)
        XCTAssertEqual(requested.map(\.standardizedFileURL), [urlB.standardizedFileURL])
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlA.standardizedFileURL)
        XCTAssertEqual(caretOffsetInState(state), 4)
    }

    /// AGENTS.md 回归：慢跳转 B 的文件加载比新跳转 C 晚完成，B 返回后不得覆盖 C 的光标。
    func testSupersededSlowJumpFinishingLoadLateDoesNotOverwriteNewerCaret() async {
        let urlA = URL(fileURLWithPath: "/tmp/SlowOrigin.swift")
        let urlB = URL(fileURLWithPath: "/tmp/SlowB.swift")
        let urlC = URL(fileURLWithPath: "/tmp/SlowC.swift")
        let textA = "alpha beta gamma delta epsilon zeta eta theta\n"
        let textB = "one two three four five six seven eight nine ten eleven\n"
        let textC = "red green blue yellow purple orange black white pink brown gray\n"
        let state = makeNavigationState(text: textA, url: urlA)
        state.navigateToCursorPositions([cursorPosition(atOffset: 6, in: textA)])

        let offsetB = 30
        let offsetC = 11
        state.internalLocationFileOpener = { target in
            if target.standardizedFileURL == urlC.standardizedFileURL {
                state.completeFileLoadForTesting(url: urlC, text: textC)
            }
            // B 的加载故意不完成，模拟磁盘/会话加载挂起
        }

        let slowBTask = Task { @MainActor [state] in
            await state.jumpToLocationAsync(url: urlB, position: cursorPosition(atOffset: offsetB, in: textB))
        }
        let bStarted = await waitUntilNavigationCondition { state.locationHistory.canGoBack }
        XCTAssertTrue(bStarted)

        // 用未受 state.locationNavigationTask 追踪的独立 Task 发 C，只通过 generation 使 B 失效
        let fastCTask = Task { @MainActor [state] in
            await state.jumpToLocationAsync(url: urlC, position: cursorPosition(atOffset: offsetC, in: textC))
        }
        let cSucceeded = await fastCTask.value
        XCTAssertTrue(cSucceeded)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlC.standardizedFileURL)
        XCTAssertEqual(caretOffsetInState(state), offsetC)

        // B 的慢加载此刻才真正完成并切到 B 的缓冲区
        state.completeFileLoadForTesting(url: urlB, text: textB)
        let bResult = await slowBTask.value
        XCTAssertFalse(bResult)
        XCTAssertNotEqual(caretOffsetInState(state), offsetB)
        XCTAssertEqual(caretOffsetInState(state), offsetC)
    }

    /// AGENTS.md 回归：B 已完成首次落点但还在 settle 延迟中，C 到达后 B 的 settle 不得回写。
    func testSupersededJumpDuringSettleDoesNotOverwriteNewerCaret() async {
        let urlA = URL(fileURLWithPath: "/tmp/SettleOriginA.swift")
        let urlB = URL(fileURLWithPath: "/tmp/SettleB.swift")
        let urlC = URL(fileURLWithPath: "/tmp/SettleC.swift")
        let textA = "origin caret anchor text here\n"
        let textB = "alpha beta gamma delta epsilon zeta\n"
        let textC = "red green blue yellow purple orange\n"
        let state = makeNavigationState(text: textA, url: urlA, settleNanoseconds: 250_000_000)
        state.internalLocationFileOpener = { target in
            if target.standardizedFileURL == urlB.standardizedFileURL {
                state.completeFileLoadForTesting(url: urlB, text: textB)
            } else if target.standardizedFileURL == urlC.standardizedFileURL {
                state.completeFileLoadForTesting(url: urlC, text: textC)
            }
        }
        let offsetB = 25
        let offsetC = 4

        let slowSettleB = Task { @MainActor [state] in
            await state.jumpToLocationAsync(url: urlB, position: cursorPosition(atOffset: offsetB, in: textB))
        }
        let bLanded = await waitUntilNavigationCondition { caretOffsetInState(state) == offsetB }
        XCTAssertTrue(bLanded)

        let cSucceeded = await state.jumpToLocationAsync(url: urlC, position: cursorPosition(atOffset: offsetC, in: textC))
        XCTAssertTrue(cSucceeded)
        XCTAssertEqual(caretOffsetInState(state), offsetC)

        let bResult = await slowSettleB.value
        XCTAssertFalse(bResult)
        XCTAssertEqual(caretOffsetInState(state), offsetC)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlC.standardizedFileURL)
    }

    func testCancelledJumpDoesNotApplyCaret() async {
        let urlA = URL(fileURLWithPath: "/tmp/CancelA.swift")
        let urlB = URL(fileURLWithPath: "/tmp/CancelB.swift")
        let textA = "alpha beta gamma\n"
        let state = makeNavigationState(text: textA, url: urlA)
        state.navigateToCursorPositions([cursorPosition(atOffset: 0, in: textA)])
        state.internalLocationFileOpener = { _ in } // never loads

        let task = Task { @MainActor [state] in
            await state.jumpToLocationAsync(url: urlB, position: CursorPosition(line: 1, column: 5))
        }
        task.cancel()
        let result = await task.value
        XCTAssertFalse(result)
        XCTAssertEqual(caretOffsetInState(state), 0)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, urlA.standardizedFileURL)
    }
}
#endif

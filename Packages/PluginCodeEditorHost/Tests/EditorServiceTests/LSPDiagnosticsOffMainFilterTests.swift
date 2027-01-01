#if canImport(XCTest)
import Foundation
import LanguageServerProtocol
import XCTest
@testable import EditorService

private actor FilterTestLatch {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if isOpen {
                continuation.resume()
            } else {
                waiters.append(continuation)
            }
        }
    }
}

@MainActor
final class LSPDiagnosticsOffMainFilterTests: XCTestCase {
    private nonisolated static func makeDiagnostic(message: String) -> Diagnostic {
        Diagnostic(
            range: LSPRange(
                start: Position(line: 0, character: 0),
                end: Position(line: 0, character: 1)
            ),
            severity: .error,
            message: message
        )
    }

    private nonisolated static func makeParams(uri: String, message: String) -> PublishDiagnosticsParams {
        PublishDiagnosticsParams(uri: uri, diagnostics: [Self.makeDiagnostic(message: message)])
    }

    private nonisolated static func writeCompileDatabase(_ modules: [String], at url: URL, mtime: TimeInterval) throws {
        let entries = modules.map { ["module_name": $0] }
        let data = try JSONSerialization.data(withJSONObject: entries)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: mtime)],
            ofItemAtPath: url.path
        )
    }

    func testOffMainFilterMatchesLegacyFilterAndInvalidatesCacheByMtime() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LSPFilterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let compileURL = directory.appendingPathComponent(".compile")
        let buildServerPath = directory.appendingPathComponent("buildServer.json").path
        try Self.writeCompileDatabase(["KnownMod"], at: compileURL, mtime: 1_700_000_000)

        let plainInputs: [[Diagnostic]] = [
            [],
            [Self.makeDiagnostic(message: "Cannot find type 'Foo' in scope"), Self.makeDiagnostic(message: "Unused variable")],
        ]
        for input in plainInputs {
            XCTAssertEqual(
                LSPDiagnosticBuildContextPolicy.filteredDiagnostics(input, readyBuildServerPath: nil),
                LSPDiagnosticBuildContextPolicy.filteredDiagnostics(input, buildServerPathAvailable: false)
            )
        }

        let mixed = [
            Self.makeDiagnostic(message: "Cannot find type 'Foo' in scope"),
            Self.makeDiagnostic(message: "No such module 'KnownMod'"),
            Self.makeDiagnostic(message: "No such module 'UnknownMod'"),
        ]
        XCTAssertEqual(
            LSPDiagnosticBuildContextPolicy.filteredDiagnostics(mixed, readyBuildServerPath: buildServerPath),
            LSPDiagnosticBuildContextPolicy.filteredDiagnostics(
                mixed,
                buildServerPathAvailable: true,
                knownModuleNames: ["KnownMod"]
            )
        )
        XCTAssertEqual(
            LSPDiagnosticBuildContextPolicy.filteredDiagnostics(mixed, readyBuildServerPath: nil).map(\.message),
            ["Cannot find type 'Foo' in scope"]
        )

        try Self.writeCompileDatabase(["KnownMod", "UnknownMod"], at: compileURL, mtime: 1_700_000_100)
        let knownAfterUpdate = LSPDiagnosticBuildContextPolicy.knownModuleNames(inCompileDatabaseForBuildServerPath: buildServerPath)
        XCTAssertEqual(knownAfterUpdate, ["KnownMod", "UnknownMod"])
        XCTAssertEqual(
            LSPDiagnosticBuildContextPolicy.filteredDiagnostics(mixed, readyBuildServerPath: buildServerPath).map(\.message),
            ["Cannot find type 'Foo' in scope"]
        )
    }

    func testKnownModuleNamesConcurrentAccessNeverReturnsMixedGenerationSets() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LSPFilterRaceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let compileURL = directory.appendingPathComponent(".compile")
        let buildServerPath = directory.appendingPathComponent("buildServer.json").path
        var pairs: Set<Set<String>> = [["M0", "M1"]]
        for index in 0..<20 {
            pairs.insert(["P\(index)_0", "P\(index)_1"])
        }
        let validPairs = pairs
        try Self.writeCompileDatabase(["M0", "M1"], at: compileURL, mtime: 1_700_000_000)

        let results = await withTaskGroup(of: Bool.self, returning: [Bool].self) { group in
            for _ in 0..<16 {
                group.addTask {
                    for _ in 0..<40 {
                        let modules = LSPDiagnosticBuildContextPolicy.knownModuleNames(inCompileDatabaseForBuildServerPath: buildServerPath)
                        let isCompletePair = validPairs.contains(where: { $0 == modules }) && modules.count == 2
                        if !isCompletePair { return false }
                        let filtered = LSPDiagnosticBuildContextPolicy.filteredDiagnostics(
                            [Self.makeDiagnostic(message: "No such module 'M0'")],
                            readyBuildServerPath: buildServerPath
                        )
                        if filtered.count > 1 { return false }
                    }
                    return true
                }
            }
            for index in 0..<20 {
                group.addTask { @Sendable in
                    let pair = index == 0 ? ["M0", "M1"] : ["P\(index)_0", "P\(index)_1"]
                    try? Self.writeCompileDatabase(pair, at: compileURL, mtime: 1_700_001_000 + TimeInterval(index) * 10)
                    return true
                }
            }
            var allOK: [Bool] = []
            for await ok in group {
                allOK.append(ok)
            }
            return allOK
        }

        XCTAssertEqual(results.count, 36)
        XCTAssertTrue(results.allSatisfy { $0 })
    }

    func testLSPServiceOutOfOrderFilterResultsOnlyNewestWritesBack() async {
        let service = LSPService()
        let uri = "file:///tmp/lsp-filter-order.swift"
        service.setDocumentContextForTesting(uri: uri, generation: 1)

        let startedLatch = FilterTestLatch()
        let releaseLatch = FilterTestLatch()
        service.diagnosticsFilterComputeForTesting = { diagnostics, _ in
            if diagnostics.first?.message == "slow-first" {
                await startedLatch.open()
                await releaseLatch.wait()
                return [Diagnostic(
                    range: LSPRange(start: Position(line: 0, character: 0), end: Position(line: 0, character: 1)),
                    severity: .error,
                    message: "STALE_RESULT"
                )]
            }
            return [Diagnostic(
                range: LSPRange(start: Position(line: 0, character: 0), end: Position(line: 0, character: 1)),
                severity: .error,
                message: "FRESH_RESULT"
            )]
        }

        service.handlePublishDiagnostics(Self.makeParams(uri: uri, message: "slow-first"))
        await startedLatch.wait()
        service.handlePublishDiagnostics(Self.makeParams(uri: uri, message: "fast-second"))
        await service.waitForDiagnosticsFilterForTesting()
        XCTAssertEqual(service.currentDiagnostics.map(\.message), ["FRESH_RESULT"])

        await releaseLatch.open()
        try? await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(service.currentDiagnostics.map(\.message), ["FRESH_RESULT"], "先发的慢过滤晚到后不得覆盖后发的过滤结果")
    }

    func testLSPServiceStaleFilterDroppedAfterGenerationChangeAndRealFilterWritesBack() async {
        let uri = "file:///tmp/lsp-filter-generation.swift"
        let service = LSPService()
        service.setDocumentContextForTesting(uri: uri, generation: 10)

        let startedLatch = FilterTestLatch()
        let releaseLatch = FilterTestLatch()
        service.diagnosticsFilterComputeForTesting = { _, _ in
            await startedLatch.open()
            await releaseLatch.wait()
            return [Diagnostic(
                range: LSPRange(start: Position(line: 0, character: 0), end: Position(line: 0, character: 1)),
                severity: .error,
                message: "LATE_STALE"
            )]
        }

        service.handlePublishDiagnostics(Self.makeParams(uri: uri, message: "pending"))
        await startedLatch.wait()
        // 同一 URI 重新打开（代际递增）后，旧代际的过滤结果不得再写回。
        service.setDocumentContextForTesting(uri: uri, generation: 11)
        await releaseLatch.open()
        try? await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertTrue(service.currentDiagnostics.isEmpty)

        let realService = LSPService()
        realService.setDocumentContextForTesting(uri: uri, generation: 1)
        realService.handlePublishDiagnostics(
            PublishDiagnosticsParams(
                uri: uri,
                diagnostics: [
                    Self.makeDiagnostic(message: "No such module 'FooKit'"),
                    Self.makeDiagnostic(message: "Cannot find type 'Bar' in scope"),
                ]
            )
        )
        await realService.waitForDiagnosticsFilterForTesting()
        XCTAssertEqual(realService.currentDiagnostics.map(\.message), ["Cannot find type 'Bar' in scope"])
    }
}
#endif

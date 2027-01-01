import Foundation
import LanguageServerProtocol

/// Filters SourceKit diagnostics that are expected before Xcode build context is ready.
enum LSPDiagnosticBuildContextPolicy {
    // MARK: - 缓存

    /// `moduleNamesCache` 可能被后台并发读取（diagnostics 过滤已移到非主线程），
    /// 用锁保护字典访问；缓存条数有上限，避免打开多项目后无限增长。
    private final class ModuleNamesCacheBox: @unchecked Sendable {
        let lock = NSLock()
        var entries: [String: (mtime: TimeInterval, modules: Set<String>)] = [:]
        var insertionOrder: [String] = []
        let maxEntries = 8
    }

    private static let cacheBox = ModuleNamesCacheBox()

    private static func getCachedModuleNames(for compileDatabasePath: String, currentMtime: TimeInterval) -> Set<String>? {
        cacheBox.lock.withLock {
            guard let cached = cacheBox.entries[compileDatabasePath],
                  cached.mtime == currentMtime else {
                return nil
            }
            return cached.modules
        }
    }

    private static func setCachedModuleNames(_ modules: Set<String>, for compileDatabasePath: String, mtime: TimeInterval) {
        cacheBox.lock.withLock {
            if cacheBox.entries[compileDatabasePath] == nil {
                cacheBox.insertionOrder.append(compileDatabasePath)
            }
            cacheBox.entries[compileDatabasePath] = (mtime: mtime, modules: modules)
            while cacheBox.insertionOrder.count > cacheBox.maxEntries {
                let evicted = cacheBox.insertionOrder.removeFirst()
                if evicted != compileDatabasePath {
                    cacheBox.entries.removeValue(forKey: evicted)
                }
            }
        }
    }
    static func isNoSuchModuleDiagnostic(_ message: String) -> Bool {
        message.localizedCaseInsensitiveContains("no such module")
    }

    static func noSuchModuleName(from message: String) -> String? {
        guard isNoSuchModuleDiagnostic(message),
              let start = message.firstIndex(of: "'") else {
            return nil
        }
        let nameStart = message.index(after: start)
        guard let end = message[nameStart...].firstIndex(of: "'") else {
            return nil
        }
        let name = message[nameStart..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func shouldPublishDiagnostic(
        _ diagnostic: Diagnostic,
        buildServerPathAvailable: Bool,
        knownModuleNames: Set<String> = []
    ) -> Bool {
        guard let missingModuleName = noSuchModuleName(from: diagnostic.message) else {
            return true
        }
        guard buildServerPathAvailable else { return false }
        return !knownModuleNames.contains(missingModuleName)
    }

    static func filteredDiagnostics(
        _ diagnostics: [Diagnostic],
        buildServerPathAvailable: Bool,
        knownModuleNames: Set<String> = []
    ) -> [Diagnostic] {
        diagnostics.filter {
            shouldPublishDiagnostic(
                $0,
                buildServerPathAvailable: buildServerPathAvailable,
                knownModuleNames: knownModuleNames
            )
        }
    }

    static func knownModuleNames(inCompileDatabaseForBuildServerPath buildServerPath: String) -> Set<String> {
        let compileDatabasePath = (buildServerPath as NSString)
            .deletingLastPathComponent
            .appending("/.compile")

        // 获取文件 mtime
        let fileURL = URL(fileURLWithPath: compileDatabasePath)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: compileDatabasePath),
              let mtime = attributes[.modificationDate] as? Date else {
            return []
        }
        let mtimeInterval = mtime.timeIntervalSince1970

        // 缓存命中检查
        if let cached = getCachedModuleNames(for: compileDatabasePath, currentMtime: mtimeInterval) {
            return cached
        }

        // 读取并解析
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        let modules = Set(entries.compactMap { entry in
            (entry["module_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })

        // 读完复核 mtime：若构建服务器在读取途中重写了 `.compile`，不缓存可能混写的快照。
        let mtimeAfterRead = (try? FileManager.default.attributesOfItem(atPath: compileDatabasePath))?[.modificationDate] as? Date
        if mtimeAfterRead?.timeIntervalSince1970 == mtimeInterval {
            setCachedModuleNames(modules, for: compileDatabasePath, mtime: mtimeInterval)
        }

        return modules
    }

    /// 后台线程入口：多数 diagnostics 不包含 `"no such module"`，此时
    /// `shouldPublishDiagnostic` 恒为 `true`，直接原样返回，连 `.compile` 的 stat/解析都省掉。
    static func filteredDiagnostics(
        _ diagnostics: [Diagnostic],
        readyBuildServerPath buildServerPath: String?
    ) -> [Diagnostic] {
        guard diagnostics.contains(where: { isNoSuchModuleDiagnostic($0.message) }) else {
            return diagnostics
        }
        guard let buildServerPath else {
            return filteredDiagnostics(diagnostics, buildServerPathAvailable: false)
        }
        let known = knownModuleNames(inCompileDatabaseForBuildServerPath: buildServerPath)
        return filteredDiagnostics(
            diagnostics,
            buildServerPathAvailable: true,
            knownModuleNames: known
        )
    }
}

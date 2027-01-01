import Foundation

/// 内置常用语言服务器发现与注册。
///
/// - 仅通过文件系统查找可执行文件（不 fork 子进程），结果按二进制名缓存。
/// - 不覆盖语言插件已注册的 provider（`LSPConfig.isRegistered(for:)` 为 true 时跳过）。
/// - provider 延迟求值：注册时机器上未安装的服务器，安装后调用 `LSPConfig.resetCache()` 即可生效。
public enum LSPBuiltInServerRegistration {
    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var executableCache: [String: String?] = [:]

    public static func registerBuiltInServers() {
        registerSourceKitLSP()
        registerClangd()
        registerTypeScript()
        registerPython()
        registerGo()
        registerRust()
    }

    static func resetExecutableCache() {
        cacheLock.lock()
        executableCache.removeAll()
        cacheLock.unlock()
    }

    // MARK: - Registration

    private static func registerSourceKitLSP() {
        guard !LSPConfig.isRegistered(for: "swift") else { return }
        LSPConfig.registerServerProvider(for: "swift") {
            guard let path = cachedLocate(key: "sourcekit-lsp") else { return nil }
            return LSPConfig.ServerConfig(languageId: "swift", execPath: path, arguments: [])
        }
    }

    private static func registerClangd() {
        for languageId in ["c", "cpp", "objective-c", "objective-cpp"] where !LSPConfig.isRegistered(for: languageId) {
            LSPConfig.registerServerProvider(for: languageId) {
                guard let path = cachedLocate(key: "clangd") else { return nil }
                return LSPConfig.ServerConfig(
                    languageId: languageId,
                    execPath: path,
                    arguments: ["--background-index"]
                )
            }
        }
    }

    private static func registerTypeScript() {
        for languageId in ["typescript", "typescriptreact", "javascript", "javascriptreact"]
        where !LSPConfig.isRegistered(for: languageId) {
            LSPConfig.registerServerProvider(for: languageId) {
                guard let path = cachedLocate(key: "typescript-language-server") else { return nil }
                return LSPConfig.ServerConfig(
                    languageId: languageId,
                    execPath: path,
                    arguments: ["--stdio"]
                )
            }
        }
    }

    private static func registerPython() {
        guard !LSPConfig.isRegistered(for: "python") else { return }
        LSPConfig.registerServerProvider(for: "python") {
            if let pyright = cachedLocate(key: "pyright-langserver") {
                return LSPConfig.ServerConfig(
                    languageId: "python",
                    execPath: pyright,
                    arguments: ["--stdio"]
                )
            }
            if let basedpyright = cachedLocate(key: "basedpyright-langserver") {
                return LSPConfig.ServerConfig(
                    languageId: "python",
                    execPath: basedpyright,
                    arguments: ["--stdio"]
                )
            }
            if let pylsp = cachedLocate(key: "pylsp") {
                return LSPConfig.ServerConfig(languageId: "python", execPath: pylsp, arguments: [])
            }
            return nil
        }
    }

    private static func registerGo() {
        guard !LSPConfig.isRegistered(for: "go") else { return }
        LSPConfig.registerServerProvider(for: "go") {
            guard let path = cachedLocate(key: "gopls") else { return nil }
            return LSPConfig.ServerConfig(languageId: "go", execPath: path, arguments: [])
        }
    }

    private static func registerRust() {
        guard !LSPConfig.isRegistered(for: "rust") else { return }
        LSPConfig.registerServerProvider(for: "rust") {
            guard let path = cachedLocate(key: "rust-analyzer") else { return nil }
            return LSPConfig.ServerConfig(languageId: "rust", execPath: path, arguments: [])
        }
    }

    // MARK: - Cached Lookup

    private static func cachedLocate(key: String) -> String? {
        cacheLock.lock()
        if let cached = executableCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let found = locateExecutable(named: key)

        cacheLock.lock()
        executableCache[key] = found
        cacheLock.unlock()
        return found
    }

    static func defaultFileExists(_ path: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }

    static func locateExecutable(
        named name: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory(),
        fileManager: FileManager = .default,
        fileExists: (String) -> Bool = defaultFileExists
    ) -> String? {
        if name == "sourcekit-lsp",
           let fromEnv = environment["SOURCEKIT_LSP_PATH"],
           !fromEnv.isEmpty,
           fileExists(fromEnv) {
            return fromEnv
        }
        let pathDirs = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { !$0.isEmpty }
        let dirs = candidateDirectories(
            for: name,
            environment: environment,
            homeDirectory: homeDirectory,
            pathDirectories: pathDirs,
            fileManager: fileManager
        )
        return firstExecutable(in: dirs, name: name, fileExists: fileExists)
    }

    static func firstExecutable(
        in directories: [String],
        name: String,
        fileExists: (String) -> Bool
    ) -> String? {
        var seen = Set<String>()
        for dir in directories {
            let full = (dir as NSString).appendingPathComponent(name)
            guard seen.insert(full).inserted else { continue }
            if fileExists(full) {
                return full
            }
        }
        return nil
    }

    static func candidateDirectories(
        for name: String,
        environment: [String: String],
        homeDirectory: String,
        pathDirectories: [String],
        fileManager: FileManager = .default
    ) -> [String] {
        let home = homeDirectory as NSString
        var dirs: [String] = []

        switch name {
        case "sourcekit-lsp":
            if let devDir = environment["DEVELOPER_DIR"], !devDir.isEmpty {
                dirs.append("\(devDir)/Toolchains/XcodeDefault.xctoolchain/usr/bin")
            }
            for linkPath in ["/var/db/xcode_select_link"] {
                if let dest = try? fileManager.destinationOfSymbolicLink(atPath: linkPath), !dest.isEmpty {
                    dirs.append("\(dest)/Toolchains/XcodeDefault.xctoolchain/usr/bin")
                }
            }
            dirs.append("/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin")
            dirs.append("/Applications/Xcode-beta.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin")
            for toolchainRoot in ["/Library/Developer/Toolchains", home.appendingPathComponent("Library/Developer/Toolchains")] {
                if let entries = try? fileManager.contentsOfDirectory(atPath: toolchainRoot) {
                    let toolchains = entries
                        .filter { $0.hasSuffix(".xctoolchain") }
                        .sorted { lhs, rhs in
                            if lhs == "swift-latest.xctoolchain" { return true }
                            if rhs == "swift-latest.xctoolchain" { return false }
                            return lhs.localizedStandardCompare(rhs) == .orderedDescending
                        }
                    for entry in toolchains {
                        dirs.append("\(toolchainRoot)/\(entry)/usr/bin")
                    }
                }
            }
            dirs.append("/usr/bin")

        case "clangd":
            if let devDir = environment["DEVELOPER_DIR"], !devDir.isEmpty {
                dirs.append("\(devDir)/Toolchains/XcodeDefault.xctoolchain/usr/bin")
            }
            dirs.append("/opt/homebrew/opt/llvm/bin")
            dirs.append("/opt/homebrew/bin")
            dirs.append("/usr/local/bin")

        case "typescript-language-server":
            dirs.append("/opt/homebrew/bin")
            dirs.append("/usr/local/bin")
            dirs.append(home.appendingPathComponent(".local/bin"))
            dirs.append(home.appendingPathComponent(".volta/bin"))
            dirs.append(home.appendingPathComponent(".bun/bin"))
            let nvmRoot = home.appendingPathComponent(".nvm/versions/node")
            if let versions = try? fileManager.contentsOfDirectory(atPath: nvmRoot) {
                for version in versions.sorted(by: { $0.localizedStandardCompare($1) == .orderedDescending }) {
                    dirs.append("\(nvmRoot)/\(version)/bin")
                }
            }

        case "pyright-langserver", "basedpyright-langserver", "pylsp":
            if let venv = environment["VIRTUAL_ENV"], !venv.isEmpty {
                dirs.append("\(venv)/bin")
            }
            let pythonRoot = home.appendingPathComponent("Library/Python")
            if let versions = try? fileManager.contentsOfDirectory(atPath: pythonRoot) {
                for version in versions.sorted(by: { $0.localizedStandardCompare($1) == .orderedDescending }) {
                    dirs.append("\(pythonRoot)/\(version)/bin")
                }
            }
            dirs.append(home.appendingPathComponent(".local/bin"))
            dirs.append("/opt/homebrew/bin")
            dirs.append("/usr/local/bin")

        case "gopls":
            if let goPath = environment["GOPATH"], !goPath.isEmpty {
                for part in goPath.split(separator: ":") where !part.isEmpty {
                    dirs.append("\(part)/bin")
                }
            }
            dirs.append(home.appendingPathComponent("go/bin"))
            dirs.append("/opt/homebrew/bin")
            dirs.append("/usr/local/bin")

        case "rust-analyzer":
            dirs.append(home.appendingPathComponent(".cargo/bin"))
            dirs.append("/opt/homebrew/bin")
            dirs.append("/usr/local/bin")

        default:
            break
        }

        dirs.append(contentsOf: pathDirectories)
        return dirs
    }
}

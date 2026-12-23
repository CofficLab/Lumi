import Foundation

enum QoderCLILocator {
    static let officialInstallCommand = "curl -fsSL https://static.qoder.com.cn/qoder-cli-cn/install.sh | bash"
    static let patPageURL = URL(string: "https://qoder.cn/account/integrations")!

    /// 只匹配中国版入口（qoderclicn / qodercn），绝不使用国际版 qodercli（连 qoder.com，额度不互通）。
    static func locate(
        customPath: String?,
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: String = NSHomeDirectory()
    ) -> String? {
        let trimmedCustom = customPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedCustom.isEmpty {
            return isExecutable(trimmedCustom, fileManager: fileManager) ? trimmedCustom : nil
        }

        var candidates: [String] = [
            "\(homeDirectory)/.local/bin/qoderclicn",
        ]
        candidates += versionedBinaries(
            directory: "\(homeDirectory)/.qoder-cn/bin/qoderclicn",
            fileManager: fileManager
        )
        candidates += [
            "\(homeDirectory)/.qoder-cn/entry/qodercn",
            "\(homeDirectory)/.local/bin/qodercn",
        ]
        for path in candidates where isExecutable(path, fileManager: fileManager) {
            return path
        }

        var pathDirs = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        pathDirs += ["/opt/homebrew/bin", "/usr/local/bin"]
        for dir in pathDirs where dir.hasPrefix("/") {
            for name in ["qoderclicn", "qodercn"] {
                let path = "\(dir)/\(name)"
                if isExecutable(path, fileManager: fileManager) {
                    return path
                }
            }
        }
        return nil
    }

    static func parseModelsListOutput(_ text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line != "MODEL", !line.contains(" ") else { continue }
            if seen.insert(line).inserted {
                result.append(line)
            }
        }
        return result
    }

    private static func versionedBinaries(directory: String, fileManager: FileManager) -> [String] {
        guard let items = try? fileManager.contentsOfDirectory(atPath: directory) else { return [] }
        return items
            .filter { $0.hasPrefix("qoderclicn-") }
            .sorted(by: >)
            .map { "\(directory)/\($0)" }
    }

    private static func isExecutable(_ path: String, fileManager: FileManager) -> Bool {
        fileManager.isExecutableFile(atPath: path) &&
            fileManager.fileExists(atPath: path)
    }
}

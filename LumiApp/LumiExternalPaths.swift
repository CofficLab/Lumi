import Foundation
import KernelCore
import LumiFactory
import ProviderExternalFile

/// Finder 右键扩展的 `lumi://finder/*` 深链与外部文件 / 目录的派发。
///
/// 深链不能交给内核：它要改的是 Finder 自己的偏好，与 Lumi 的数据无关；
/// 其余路径交给 `KernelFactory`，目录切换当前项目、文件交给已注册的处理插件。
@MainActor
enum LumiExternalPaths {
    static func open(_ url: URL, kernel: KernelCoreContainer) {
        if handleFinderCommand(url, kernel: kernel) { return }
        guard url.isFileURL else { return }
        let path = url.standardizedFileURL.path
        Task { await openPath(path, kernel: kernel) }
    }

    /// 目录走 `openProject`、文件交给 `ExternalFileOpening`（宿主自持契约包）。
    @discardableResult
    private static func openPath(_ path: String, kernel: KernelCoreContainer) async -> Bool {
        await KernelFactory.openExternalPath(path, kernel: kernel) { url in
            kernel.resolveProvider((any ExternalFileOpening).self)?.open(url) ?? false
        }
    }

    private static func handleFinderCommand(_ url: URL, kernel: KernelCoreContainer) -> Bool {
        guard url.scheme == urlScheme, url.host == "finder" else { return false }
        switch url.path {
        case "/show-hidden": return handleShowHiddenCommand(url)
        case "/open-project": return handleOpenProjectCommand(url, kernel: kernel)
        default: return false
        }
    }

    /// 处理 `lumi://finder/show-hidden?value=true|false`。
    private static func handleShowHiddenCommand(_ url: URL) -> Bool {
        guard let value = queryValue(for: "value", in: url),
              let showHiddenFiles = Bool(value) else {
            return false
        }

        // `/usr/bin/defaults` 走 cfprefsd XPC，耗时不确定；放到后台等退出再重启 Finder，
        // 不在 MainActor 上 `waitUntilExit()` 阻塞界面。
        Task.detached(priority: .userInitiated) {
            await applyShowHiddenPreference(showHiddenFiles)
        }
        return true
    }

    private nonisolated static func applyShowHiddenPreference(_ showHiddenFiles: Bool) async {
        let status = await runProcessUntilExit(
            "/usr/bin/defaults",
            arguments: [
                "write", "com.apple.finder", "AppleShowAllFiles", "-bool",
                showHiddenFiles ? "true" : "false",
            ]
        )
        guard status == 0 else { return }
        _ = await runProcessUntilExit("/usr/bin/killall", arguments: ["Finder"])
    }

    private nonisolated static func runProcessUntilExit(
        _ executablePath: String,
        arguments: [String]
    ) async -> Int32? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32?, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: nil)
            }
        }
    }

    /// 处理 `lumi://finder/open-project?path=<文件夹绝对路径>`。
    private static func handleOpenProjectCommand(_ url: URL, kernel: KernelCoreContainer) -> Bool {
        guard let path = queryValue(for: "path", in: url),
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        // 目录走与外部拖入相同的路径语义：切换当前项目。
        let standardized = (path as NSString).standardizingPath
        Task { @MainActor in
            await openPath(standardized, kernel: kernel)
        }
        return true
    }

    private static func queryValue(for name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == name })?
            .value
    }

    private static var urlScheme: String {
        (Bundle.main.object(forInfoDictionaryKey: "LumiURLScheme") as? String) ?? "lumi"
    }
}

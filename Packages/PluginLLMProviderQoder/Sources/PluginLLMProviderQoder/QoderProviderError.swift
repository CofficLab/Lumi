import Foundation

enum QoderProviderError: Error, LocalizedError {
    case cliNotInstalled
    case invalidCLIPath(String)
    case launchFailed(String)
    case authenticationFailed
    case timeout
    case upstreamFailure(String)
    case cliExited(status: Int32, detail: String)
    case missingResult(detail: String)
    case emptyPrompt
    case platformUnsupported

    var errorDescription: String? {
        switch self {
        case .cliNotInstalled:
            return "未找到 Qoder 中国版命令行 qoderclicn。请在终端执行 \(QoderCLILocator.officialInstallCommand) 安装，或在「Qoder PAT 配置」设置页指定路径。"
        case .invalidCLIPath(let path):
            return "指定的 qoderclicn 路径不可执行：\(path)。请在「Qoder PAT 配置」设置页检查或修正路径。"
        case .launchFailed(let detail):
            return "启动 qoderclicn 失败：\(detail)"
        case .authenticationFailed:
            return "Qoder PAT 认证失败：令牌无效或已过期（PAT 有效期 1 天～1 年，到期不自动刷新）。请前往 qoder.cn/account/integrations 重新生成 PAT，在「Qoder PAT 配置」设置页粘贴保存。"
        case .timeout:
            return "Qoder 响应超时，已终止本次请求。"
        case .upstreamFailure(let detail):
            if QoderStreamParser.looksLikeAuthFailure(detail) {
                return QoderProviderError.authenticationFailed.errorDescription
            }
            return "Qoder 返回错误：\(detail)"
        case .cliExited(let status, let detail):
            return "qoderclicn 异常退出（状态码 \(status)）：\(detail)"
        case .missingResult(let detail):
            return "qoderclicn 未返回结果事件。\(detail)"
        case .emptyPrompt:
            return "没有可发送给 Qoder 的用户消息。"
        case .platformUnsupported:
            return "Qoder CLI 供应商目前仅支持 macOS。"
        }
    }
}

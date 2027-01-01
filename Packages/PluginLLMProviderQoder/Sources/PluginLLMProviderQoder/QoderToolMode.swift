import Foundation

/// 工具权限档位：映射到 qoderclicn 的 `--permission-mode` 与 `--tools` 白名单。
enum QoderToolMode: String, CaseIterable, Identifiable, Sendable {
    case chatOnly
    case readOnly
    case fullAgent

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chatOnly: return "纯聊天"
        case .readOnly: return "只读工具"
        case .fullAgent: return "完整 Agent"
        }
    }

    var detailDescription: String {
        switch self {
        case .chatOnly:
            return "默认档位。关闭 Qoder 全部文件与终端工具，不读写项目文件、不执行命令；使用隔离工作目录，与 DeepSeek 等纯文本供应商一致。"
        case .readOnly:
            return "开放 Read / Glob / Grep，并仅放行 git status、git diff、git log、ls 等只读命令白名单。采用 dont_ask 模式：白名单外命令与复合命令直接拒绝，不修改文件。绑定 Lumi 当前打开的项目目录（未打开项目时回退隔离目录）。"
        case .fullAgent:
            return "开放 Qoder 内置工具集（含 Write / Edit / Bash），在 Qoder 项目目录内运行并采用 auto 权限模式（安全编辑与命令自动批准，高风险动作由安全分类器拦截）。会修改当前项目文件、执行 shell 命令，请仅在可信项目中开启。MCP 与外部配置仍保持隔离。"
        }
    }

    var permissionMode: String {
        switch self {
        case .chatOnly: return "default"
        case .readOnly: return "dont_ask"
        case .fullAgent: return "auto"
        }
    }

    var toolsArgument: String {
        switch self {
        case .chatOnly: return ""
        case .readOnly: return "Read,Glob,Grep,Bash"
        case .fullAgent: return "default"
        }
    }

    var allowedToolsArgument: String? {
        guard self == .readOnly else { return nil }
        return Self.readOnlyAllowedRules.joined(separator: ",")
    }

    /// 只读 Bash 白名单：精确命令或安全只读前缀（git branch 等可写分支不加通配符）。
    /// Qoder 权限引擎要求复合命令每个顶层片段独立命中 allow 才放行，因此 `git status && ...` 无法借前缀绕过。
    private static let readOnlyAllowedRules = [
        "Read", "Glob", "Grep",
        "Bash(git status:*)",
        "Bash(git diff:*)",
        "Bash(git log:*)",
        "Bash(git show:*)",
        "Bash(git branch)",
        "Bash(git branch --show-current)",
        "Bash(git branch -a)",
        "Bash(git tag)",
        "Bash(git remote -v)",
        "Bash(git rev-parse:*)",
        "Bash(git ls-files:*)",
        "Bash(git blame:*)",
        "Bash(git shortlog:*)",
        "Bash(git describe:*)",
        "Bash(ls:*)",
        "Bash(pwd)",
        "Bash(head:*)",
        "Bash(tail:*)",
        "Bash(wc:*)",
        "Bash(file:*)",
        "Bash(which:*)",
    ]
}

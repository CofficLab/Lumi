import SwiftUI
#if os(macOS)
import AppKit
#endif

@MainActor
struct QoderConfigView: View {
    let provider: QoderProvider

    @State private var patInput = ""
    @State private var hasSavedPAT = false
    @State private var patStatus: String?
    @State private var patStatusIsError = false

    @State private var customCLIPath = ""
    @State private var resolvedCLIPath: String?
    @State private var cliStatus: String?
    @State private var cliStatusIsError = false
    @State private var isRefreshingModels = false
    @State private var toolMode: QoderToolMode = .chatOnly

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                patGuideSection
                patInputSection
                toolModeSection
                cliSection
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 520, height: 540)
        .onAppear {
            customCLIPath = provider.settingsStore.customCLIPath
            toolMode = provider.settingsStore.toolMode
            refreshStatus()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text("Qoder（中国站）")
                    .font(.title3.bold())
                Spacer()
                Label(hasSavedPAT ? "已保存 PAT" : "未保存 PAT", systemImage: hasSavedPAT ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(hasSavedPAT ? Color.green : Color.orange)
                    .font(.callout)
            }
            Text("在 Lumi 中直接使用 Qoder 中国站订阅额度聊天。模型选择器中选择「Qoder」供应商即可，模型列表与 Qoder CLI 同步。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var patGuideSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("第一步：获取个人访问令牌（PAT）")
                    .font(.headline)
                Text("1. 使用你的 Qoder 中国站账号（与 Qoder CN App 同一账号、共享额度）登录网页后创建 PAT。\n2. 有效期可选 1 天～1 年；页面没有权限（Scope）勾选项，保持默认即可。\n3. 创建后令牌只完整显示一次，请立即复制。PAT 到期不会自动续期，需重新生成后粘贴到下方。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link(destination: QoderCLILocator.patPageURL) {
                    Label("去 qoder.cn 获取 PAT", systemImage: "arrow.up.right.square")
                }
                .font(.callout.weight(.medium))
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var patInputSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("第二步：粘贴并保存 PAT")
                    .font(.headline)
                Text("PAT 保存在 macOS 钥匙串（与 DeepSeek 等供应商 API Key 同一存储），不会写入配置文件。设置好后回到聊天界面，在模型选择器选 Qoder 下的模型即可开始对话。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SecureField(hasSavedPAT ? "已保存 PAT；如需更换请粘贴新 PAT" : "粘贴从 qoder.cn 复制的 PAT", text: $patInput)
                    .textFieldStyle(.roundedBorder)
                    .disableAutocorrection(true)
                HStack(spacing: 12) {
                    Button("保存 PAT") { savePAT() }
                        .buttonStyle(.borderedProminent)
                        .disabled(patInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("清除已保存 PAT", role: .destructive) { clearPAT() }
                        .disabled(!hasSavedPAT)
                }
                if let patStatus {
                    Text(patStatus)
                        .font(.caption)
                        .foregroundStyle(patStatusIsError ? Color.red : Color.green)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var toolModeSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("工具权限（受控 Agent 档位）")
                    .font(.headline)
                Picker("工具权限档位", selection: $toolMode) {
                    ForEach(QoderToolMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(toolMode.detailDescription)
                    .font(.callout)
                    .foregroundStyle(toolMode == .fullAgent ? Color.orange : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("工具由 Qoder CLI 自行执行并消耗 Qoder 额度；Lumi 自身的文件/终端工具不会重复挂载。切换档位后下一条消息会自动开启新会话并带上历史上下文。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onChange(of: toolMode) { newValue in
                provider.settingsStore.toolMode = newValue
            }
        }
    }

    private var cliSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("命令行环境（qoderclicn 中国版）")
                    .font(.headline)
                Text("Lumi 通过本机 qoderclicn 子进程调用 Qoder（不是国际版 qodercli，两者额度不互通）。文件与终端能力取决于上方「工具权限」档位，默认纯聊天关闭全部工具。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let resolvedCLIPath {
                    Label("已检测到 CLI：\(resolvedCLIPath)", systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.green)
                        .textSelection(.enabled)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("未检测到 qoderclicn，请在终端执行官方安装命令后重启或点「重新检测」", systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.orange)
                        Text(QoderCLILocator.officialInstallCommand)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(6)
                            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                        Button("复制安装命令") {
                            copyToPasteboard(QoderCLILocator.officialInstallCommand)
                        }
                    }
                }

                HStack {
                    TextField("自定义 qoderclicn 路径（可选，留空自动查找）", text: $customCLIPath)
                        .textFieldStyle(.roundedBorder)
                    Button("应用路径") {
                        provider.settingsStore.customCLIPath = customCLIPath
                        customCLIPath = provider.settingsStore.customCLIPath
                        refreshStatus()
                    }
                    Button("重新检测") {
                        refreshStatus()
                    }
                }

                HStack(spacing: 12) {
                    Button(isRefreshingModels ? "正在拉取模型…" : "测试 PAT 并刷新模型列表") {
                        refreshModels()
                    }
                    .disabled(isRefreshingModels)
                    if isRefreshingModels {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if let cliStatus {
                    Text(cliStatus)
                        .font(.caption)
                        .foregroundStyle(cliStatusIsError ? Color.red : Color.green)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func refreshStatus() {
        hasSavedPAT = provider.hasApiKey()
        resolvedCLIPath = QoderCLILocator.locate(
            customPath: customCLIPath.isEmpty ? nil : customCLIPath
        )
    }

    private func savePAT() {
        let trimmed = patInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try provider.setApiKeyReportingErrors(trimmed)
            // 回读比对，确保 Keychain 写入真实生效（与内置设置页同一判据）。
            if provider.getApiKey() == trimmed {
                patInput = ""
                patStatus = "PAT 已保存到钥匙串。可到聊天界面选择 Qoder 模型开始对话。"
                patStatusIsError = false
            } else {
                patStatus = "钥匙串写入后回读不一致，保存未生效，请重试。"
                patStatusIsError = true
            }
        } catch {
            patStatus = "保存到钥匙串失败：\(error.localizedDescription)"
            patStatusIsError = true
        }
        refreshStatus()
    }

    private func clearPAT() {
        provider.removeApiKey()
        patInput = ""
        patStatus = "已清除保存的 PAT。"
        patStatusIsError = false
        refreshStatus()
    }

    private func refreshModels() {
        guard !isRefreshingModels else { return }
        isRefreshingModels = true
        cliStatus = nil
        Task { [provider] in
            do {
                try await provider.refreshModels()
                cliStatus = "连接成功，已同步 \(provider.availableModels.count) 个模型。"
                cliStatusIsError = false
            } catch {
                cliStatus = error.localizedDescription
                cliStatusIsError = true
            }
            isRefreshingModels = false
        }
    }

    private func copyToPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

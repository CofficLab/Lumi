# PluginLLMProviderQoder

把 Qoder 中国版 CLI（`qoderclicn`）包装成 Lumi 标准 LLM 供应商（`SuperLLMProvider` + `LLMStreamingProviding`），复用用户在 Qoder 中国站购买的订阅额度。默认是纯聊天供应商（体验与 DeepSeek 等一致），也可在设置页按「受控路线 A」开启只读或完整 Agent 工具档位。

## 使用方式

1. 本机已安装 `qoderclicn`（官方安装命令：`curl -fsSL https://static.qoder.com.cn/qoder-cli-cn/install.sh | bash`）。注意中国版二进制名为 `qoderclicn` / `qodercn`，与国际版 `qodercli` 配置目录、域名和额度均不互通。
2. 在聊天界面模型选择器中选择 `Qoder` 下的模型后，聊天工具栏右侧（`ChatSectionProviding` 的 `.toolbarTrailing`）会出现「Qoder」胶囊按钮（带 PAT 状态圆点：绿已保存 / 橙未配置）。当前供应商不是 Qoder 时按钮自动隐藏，**不向 Lumi 系统设置页注入配置项**。
   - 当前供应商判定：优先取 `ConversationManaging.providerID(for: selectedConversationID)`，会话未绑定时回退 `LLMManaging.selectedProviderID`；通过会话选择/模型变更观察与 `LLMManaging` 观察实时刷新。
3. 点击「Qoder」按钮打开配置弹层（Popover，宽 520、高 540 滚动布局），点「去 qoder.cn 获取 PAT」（`https://qoder.cn/account/integrations`）创建个人访问令牌：
   - 有效期可选 1 天～1 年，无权限（Scope）勾选项；
   - PAT 到期不自动刷新，认证失败时需重新生成粘贴；
   - PAT 存入 macOS 钥匙串（`com.coffic.lumi.apikey` / `DevAssistant_ApiKey_Qoder`），传给子进程环境变量 `QODERCN_PERSONAL_ACCESS_TOKEN`，绝不写日志或 UserDefaults。
4. 模型列表通过弹层内「测试 PAT 并刷新模型列表」同步 `qoderclicn --list-models`。

## 工具权限档位（受控路线 A）

在工具栏 Qoder 配置弹层的「工具权限（受控 Agent 档位）」中切换，持久化于 `UserDefaults`（key `QoderProvider.ToolMode`）：

| 档位 | `--permission-mode` | `--tools`（恒在参数末尾） | 额外规则与工作目录 |
| --- | --- | --- | --- |
| 纯聊天（默认） | `default` | `""` | 隔离工作目录 `Application Support/Lumi/QoderWorkspace/<conversationID>`，不读写项目文件 |
| 只读工具 | `dont_ask` | `Read,Glob,Grep,Bash` | `--allowed-tools` 仅放行 git 只读命令与 `ls/head/tail/wc/pwd` 等白名单（复合命令须每段独立命中才放行）；绑定 `ProjectProviding` 当前项目目录，未打开项目或路径非目录时回退隔离目录并给出提示 |
| 完整 Agent | `auto` | `default` | 开放 Qoder 内置工具集（含 `Write/Edit/Bash`），由 Qoder auto 安全分类器评估高风险动作；绑定当前项目目录 |

三档共同保持的安全约束：

- `--setting-sources ""`、空 MCP 配置 + `--strict-mcp-config`：不加载外部 settings/hooks，不挂载任何 MCP 服务器，避免外部 hook 改写权限决策。
- 工具全部由 Qoder CLI 内部执行，**不反向挂载 Lumi 工具**（模型 `supportsTools` 保持 `false`，不向 Qoder 传 Lumi 的 `request.tools`），`LLMResponse.toolCalls` 恒为 `nil`，外层 AgentLoop 不会重复执行工具。
- 工具执行进度从全量 `assistant` 消息中的 `tool_use` 块按工具 `id` 去重提取摘要，通过 `LLMStreamChunk.reasoningContent` 推入流式思考预览（`eventTitle` 不被 Lumi 消费），不写入持久化 `content` / `reasoningContent` 累加器，最终落库正文干净。
- 会话复用按 `contextKey`（工具档位 + 工作目录）隔离：档位或项目目录变化、历史压缩/编辑、重生成时新建持久化 `--session-id` 平铺重灌上下文（不使用 `--no-session-persistence` 以免下轮 `--resume` 找不到会话文件）；只有 `--resume` 增量发送时复用同一会话。请求失败或取消作废绑定，下次重灌。
- 标题生成、摘要等非流式 `complete(_:)` 一律固定纯聊天档位走无状态单轮临时目录，不污染交互会话状态，也不触碰项目目录。
- Qoder 返回的 token 计数恒为 0（真实计费单位为 credits），故 `LLMResponse` 的 token 字段返回 `nil`，`total_credits` 保留在 `rawResponseJSON` 中。

## 测试

```bash
swift test
```

离线单元测试覆盖流式防重复解析、工具进度摘要按 id 去重且不污染最终正文、错误分类（PAT 失效/上游失败/缺 result）、多轮续接/前缀失配/档位切换 `contextKey` 重灌与后续续接、三档工具参数映射与 `--tools` 末尾位置、项目目录解析与回退、隔离 `UserDefaults` 档位持久化、工具栏可见性（会话优先/全局兜底）与插件启停时 `ChatSectionProviding` 条目注册撤回、路径查找不误用国际版 `qodercli` 与测试隔离钥匙串读写。

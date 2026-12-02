# KitMail

邮件协议核心 Kit：IMAP / SMTP 会话、MIME 构建与错误模型。

本包只依赖开放协议（IMAP / SMTP），不绑定任何厂商 API；第三方 `MailCore2` 的类型被限制在包内，
不泄漏到上层。UI 与 Agent 工具由 `PluginMail` 在本包之上提供。

## Package

- Product: `KitMail`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 5.9

## 提供什么

### 核心协议

| 协议 | 说明 |
|------|------|
| `MailSessionServing` | 邮件会话的唯一依赖面：连接 / 断开 / 列文件夹 / 增量拉取摘要 / 翻页拉取历史 / 取正文 / 改标记 / 搜索 / 发信 / 追加 MIME |
| `MailSessionFactory` | 会话工厂：按账户配置 + 凭据创建会话，凭据只在创建瞬间存在，不落盘、不进日志 |

`MailSessionServing` 的关键约定：

- `fetchMessages(folder:sinceUID:limit:)` 做增量同步（只取 `uid > sinceUID`），
  `fetchMessages(folder:beforeUID:limit:)` 向历史方向翻页。
- `setFlags(uid:folder:isRead:isFlagged:)` 中任一参数为 `nil` 表示不修改该标记。
- `sendMessage(mime:)` 接收完整 RFC 5322 原始字节；`appendMessage(mime:folder:isDraft:)` 把 MIME 追加到服务端文件夹，
  `isDraft == true` 存草稿（`\Draft`），`false` 归档已发送副本（`\Seen`，不得带 `\Draft`），失败时降级为仅本地记录。
- 实现方负责线程安全（actor 或串行队列），上层只消费发布状态。

### 主要类型

| 类型 | 说明 |
|------|------|
| `MailCoreAdapter` | `MailCore2` 适配器，实现 `MailSessionServing`（唯一 import 第三方处） |
| `MailCoreAdapterFactory` | `MailSessionFactory` 实现，按账户配置创建 `MailCoreAdapter` |
| `MimeMessageBuilder` | MIME 报文构建器，生成符合 RFC 5322 / 2045 的原始字节 |
| `MimeMessageDraft` | 待构建的邮件草稿（发件人 / 收件人 / 抄送 / 密送 / 主题 / HTML 正文 / 纯文本正文 / 附件 / `inReplyTo` / `references`） |
| `MimeAttachmentData` | 构建期附件载荷（文件名 / MIME 类型 / 字节数据） |
| `MailError` | 统一错误：`authFailed` / `network` / `protocolError` / `notFound` / `offline` / `unsupported` / `invalidArgument` / `connectionInvalidated` |
| `MailUID` | IMAP UID 的协议边界与校验（RFC 3501 的 `1...2^32-1`），所有 `UInt64 → UInt32` 收窄都必须经过它 |
| `MailAccountConfig` | 账户配置（IMAP/SMTP 主机端口、用户名、登录方式、TLS），**不含密码 / refresh token** |
| `MailLoginType` | 登录方式枚举（密码 / 授权码 / OAuth 等） |
| `MailAddress` | 邮件地址（显示名 + 邮箱），提供 `rfc5322` 字符串形式 |
| `MailFolder` | IMAP 文件夹节点（路径 / 名称 / 语义分类 / 分隔符 / 未读数） |
| `MailFolderKind` | 文件夹语义分类（`INBOX` / 收件箱 / 已发送 / 草稿 / 垃圾 / 归档等），由路径推断 |
| `MailMessageSummary` | 邮件列表条目（uid、发件人、收件人、日期、已读 / 星标 / 有附件、摘要、references） |
| `MailMessageDetail` | 正文详情（HTML 正文 / 纯文本正文 / 附件 / `inReplyTo`） |
| `MailAttachment` | 附件元数据（文件名 / MIME 类型 / 大小 / 落盘地址或内存数据） |

### 能力要点

- **MIME 构建**：有 HTML 时输出 `multipart/alternative`（text/plain + text/html），有附件时升级为 `multipart/mixed`，
  回复时写入 `In-Reply-To` / `References` 头；`MimeMessageBuilder.quotedReplyText` 生成引用回复正文，
  `replyReferences` 计算引用链。
- **统一错误模型**：`MailError` 每个 case 提供 `localizedDescriptionKey`（供 xcstrings 使用）、`fallbackDescription` 兜底文案与
  不含凭据的 `logLabel`。
- **凭据卫生**：账户配置不落盘密码，Keychain 由上层（`PluginMail`）负责；连接期间账户被改写时抛 `connectionInvalidated`。
- **UID 收窄安全**：任何 `UInt64 → UInt32` 的收窄先经 `MailUID.validated`，避免越界输入触发 trap。

### 目录结构

```
Sources/KitMail/
├── KitMail.swift              # 包入口与边界说明
├── MailSessionServing.swift   # 会话协议与工厂协议
├── MailCoreAdapter.swift      # MailCore2 适配器（唯一 import 第三方处）
├── MimeMessageBuilder.swift   # MIME 报文构建
├── MailError.swift            # 统一错误
├── MailUID.swift              # IMAP UID 协议边界
├── Models/
│   ├── MailAccountConfig.swift
│   ├── MailAddress.swift
│   ├── MailAttachment.swift
│   ├── MailFolder.swift
│   ├── MailMessageDetail.swift
│   └── MailMessageSummary.swift
└── SpikeSmoke.swift          # Phase 0 Spike 冒烟验证
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `MailCore2`（本地 binary target，`Vendor/MailCore2.xcframework`） | IMAP / SMTP 协议栈实现。官方 SPM binary 只含 macOS x86_64 slice，不适用于 Apple Silicon，故由本地构建产物提供 macOS arm64 slice |

```swift
dependencies: [
    .package(path: "../KitMail"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitMail"]),
]
```

### 使用示例

```swift
import KitMail

// 1) 用账户配置 + 凭据创建会话
let account = MailAccountConfig(
    displayName: "工作邮箱",
    email: "me@example.com",
    imapHost: "imap.example.com",
    imapPort: 993,
    smtpHost: "smtp.example.com",
    smtpPort: 465,
    username: "me@example.com",
    loginType: .password,
    useTLS: true
)
let session = try await MailCoreAdapterFactory().makeSession(account: account, password: "secret")

// 2) 连接并列出文件夹
try await session.connect()
let folders = try await session.listFolders()

// 3) 增量拉取摘要并读取正文
let summaries = try await session.fetchMessages(folder: "INBOX", sinceUID: nil, limit: 20)
if let first = summaries.first {
    let detail = try await session.fetchBody(uid: first.uid, folder: "INBOX")
    print(detail.htmlBody ?? detail.plainTextBody ?? "")
}

// 4) 构建并发送邮件（MIME 原始字节）
let draft = MimeMessageDraft(
    from: MailAddress(displayName: "我", email: "me@example.com"),
    to: [MailAddress(displayName: nil, email: "you@example.com")],
    cc: [], bcc: [],
    subject: "你好",
    htmlBody: nil,
    plainTextBody: "正文",
    attachments: [],
    inReplyTo: nil, references: []
)
let mime = try MimeMessageBuilder.build(draft)
try await session.sendMessage(mime: mime)
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖模型编解码、MIME 构建、UID 边界、连接类型与回调桥接；适配器相关用例使用 mock 会话，不依赖真实邮件服务器。

# PluginProjectRAG

项目 RAG（Retrieval-Augmented Generation）插件，为 AI 提供项目代码的语义检索能力。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginProjectRAG`、`ProjectRAGEngine`、`CSQLite`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心功能

| 功能 | 说明 |
|------|------|
| 语义代码搜索 | 基于向量嵌入的代码语义检索，支持自然语言查询 |
| 精确文本搜索 | 基于 ripgrep 的正则搜索，无需索引 |
| 自动索引 | 监听项目文件变更，空闲时自动增量索引 |
| LLM 上下文注入 | 在 LLM 请求前自动注入相关代码上下文 |
| 代码导航融合 | 将搜索结果与代码导航请求融合，提供精准定位 |

### Agent 工具

| 工具 | 说明 |
|------|------|
| `search_code` | 混合代码检索：语义搜索 + 实时搜索兜底，索引未就绪时仍可用 |
| `grep` | 精确文本/正则搜索（ripgrep），无需索引，适合符号、错误串、字面量 |

### 生命周期钩子

| 钩子 | 说明 |
|------|------|
| `willSendToLLM` | 分析用户意图，自动注入项目检索上下文到 LLM 请求 |
| `projectLifecycle` | 项目打开/切换时触发索引 |

## 目录结构

```
Sources/
├── PluginProjectRAG/              # 插件主模块
│   ├── ProjectRAGPlugin.swift     # 插件入口
│   ├── ProjectRAGRuntime.swift    # 运行时单例
│   ├── Hooks/                     # 生命周期钩子
│   │   ├── ProjectRAGLLMContextHook.swift
│   │   ├── ProjectRAGProjectLifecycleHook.swift
│   │   └── RAGInjectionDeduplication.swift
│   ├── Navigation/                # 代码导航融合
│   │   └── CodeNavigationCoordinator.swift
│   ├── Observers/                 # 事件订阅
│   │   └── ProjectRAGProjectObserver.swift
│   ├── Providers/                 # Provider 实现
│   │   └── ProjectRAGProvider.swift
│   ├── Support/                   # 辅助
│   │   └── ProjectRAGSearchMemory.swift
│   └── Tools/                     # Agent 工具
│       ├── RAGCodeSearchTool.swift
│       └── RAGGrepTool.swift
│
├── ProjectRAGEngine/              # RAG 引擎（独立模块）
│   ├── Core/                      # 核心逻辑
│   │   ├── RAGConfiguration.swift
│   │   ├── RAGInjectionPolicy.swift
│   │   ├── RAGIntentAnalyzer.swift
│   │   ├── RAGLanguagePreference.swift
│   │   └── RAGQueryAnalyzer.swift
│   ├── Models/                    # 数据模型
│   │   ├── RAGChunk.swift
│   │   ├── RAGError.swift
│   │   ├── RAGIndexModels.swift
│   │   ├── RAGSearchResult.swift
│   │   └── RAGVectorTypes.swift
│   ├── Observers/                 # 引擎观察者
│   │   └── RAGIndexInterruptionObserver.swift
│   ├── Services/                  # 服务层
│   │   ├── RAGService.swift       # 主服务入口
│   │   ├── RAGIndexer.swift       # 索引器
│   │   ├── RAGIndexScheduler.swift # 空闲调度
│   │   ├── RAGRetriever.swift     # 检索器
│   │   ├── RAGContextBuilder.swift # 上下文构建
│   │   ├── RAGChunker.swift       # 文件分块
│   │   ├── RAGStore.swift         # 存储协议
│   │   ├── RAGSQLiteStore.swift   # SQLite 实现
│   │   ├── RAGProjectWatcher.swift # 文件监听
│   │   ├── RAGGrepSearcher.swift  # ripgrep 搜索
│   │   ├── RAGLexicalFileSearcher.swift
│   │   ├── RAGFilePathSearcher.swift
│   │   ├── RAGIndexingRegistry.swift
│   │   ├── RAGSQL.swift
│   │   └── Providers/             # 嵌入模型提供者
│   │       ├── RAGEmbeddingProvider.swift
│   │       ├── RAGEmbeddingFactory.swift
│   │       ├── AppleNativeEmbeddingProvider.swift
│   │       ├── NLEmbeddingModelPool.swift
│   │       └── MockEmbeddingProvider.swift
│   └── Utils/                     # 工具类
│       ├── RAGFileScanner.swift
│       ├── RAGBM25.swift
│       ├── RAGRankFusion.swift
│       ├── RAGRipgrepLocator.swift
│       └── ...
│
└── CSQLite/                       # SQLite C 扩展（vec0 向量搜索）
    ├── sqlite3.c
    └── include/
```

## 依赖

| 包 | 用途 |
|-----|------|
| `ProviderProjectRAG` | RAG 检索能力协议 |
| `ProviderProject` | 项目管理协议 |
| `ProviderConversation` | 会话管理协议 |
| `ProviderStorage` | 存储能力协议 |
| `ProviderIdleTime` | 空闲时间检测 |
| `ProviderToolManager` | Agent 工具管理协议 |
| `ProviderLifecycleHooks` | 生命周期钩子协议 |
| `ProviderLLMContext` | LLM 上下文协议 |
| `KernelCore` | 内核容器 |
| `KitAgentTool` | Agent 工具基础 |
| `KitLLM` | LLM 相关类型 |
| `LumiUI` | UI 组件 |
| `LumiLoggingKit` | 日志 |
| `LumiLocalizationKit` | 本地化 |

### 内置资源

| 资源 | 用途 |
|------|------|
| `vec0.dylib` | SQLite 向量搜索扩展 |
| `rg` | ripgrep 二进制（精确文本搜索） |

## 数据持久化

索引数据持久化在插件专属目录下：

```
~/Library/Application Support/com.coffic.Lumi/db_{debug|production}_v6/
└── com.coffic.lumi.plugin.project.rag/
    └── rag.sqlite
```

- 插件 ID：`com.coffic.lumi.plugin.project.rag`
- 历史目录名：`RAG`（通过 `PluginDataMigrating` 自动迁移）

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginProjectRAG"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginProjectRAG"]),
]
```

## Testing

From this package directory:

```sh
swift test
```

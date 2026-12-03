import Foundation

// MARK: - 匹配类型

public enum ProjectRAGMatchKind: String, Sendable, Equatable {
    case semantic
    case indexedLexical
    case filesystemLexical
    case filesystemPath
}

// MARK: - 行范围

public struct ProjectRAGLineRange: Sendable, Equatable {
    public let startLine: Int
    public let endLine: Int

    public init(startLine: Int, endLine: Int) {
        self.startLine = startLine
        self.endLine = max(startLine, endLine)
    }
}

// MARK: - 搜索结果

public struct ProjectRAGSearchResult: Sendable, Equatable {
    public let content: String
    public let source: String
    public let score: Float
    public let matchKind: ProjectRAGMatchKind
    public let lineRange: ProjectRAGLineRange?

    public init(
        content: String,
        source: String,
        score: Float,
        matchKind: ProjectRAGMatchKind,
        lineRange: ProjectRAGLineRange?
    ) {
        self.content = content
        self.source = source
        self.score = score
        self.matchKind = matchKind
        self.lineRange = lineRange
    }

    public init(content: String, source: String, score: Float, matchKind: ProjectRAGMatchKind) {
        self.init(content: content, source: source, score: score, matchKind: matchKind, lineRange: nil)
    }

    public init(content: String, source: String, score: Float) {
        self.init(content: content, source: source, score: score, matchKind: .semantic, lineRange: nil)
    }
}

// MARK: - 搜索响应

public struct ProjectRAGResponse: Sendable, Equatable {
    public let query: String
    public let results: [ProjectRAGSearchResult]

    public init(query: String, results: [ProjectRAGSearchResult]) {
        self.query = query
        self.results = results
    }
}

// MARK: - 索引状态

public struct ProjectRAGIndexStatus: Sendable, Equatable {
    public let projectPath: String
    public let lastIndexedAt: Date
    public let fileCount: Int
    public let chunkCount: Int
    public let isStale: Bool

    public init(
        projectPath: String,
        lastIndexedAt: Date,
        fileCount: Int,
        chunkCount: Int,
        isStale: Bool
    ) {
        self.projectPath = projectPath
        self.lastIndexedAt = lastIndexedAt
        self.fileCount = fileCount
        self.chunkCount = chunkCount
        self.isStale = isStale
    }
}

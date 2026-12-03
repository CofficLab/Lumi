import Foundation
import SwiftData

/// Append-only audit trail of user approval decisions for high-risk tools.
///
/// Every decision made through `executeAuthorized` / `rejectAuthorized` is
/// recorded with its tool, conversation, turn, and risk level, so users can
/// review what was permitted and when. Stored in its own SQLite file (separate
/// from the tool-call log) so the schema evolves independently.
@MainActor
public final class ApprovalAuditStore {
    /// Maximum retained records.
    public static let retentionLimit = 500

    private let modelContext: ModelContext?
    public let directory: URL

    init(modelContext: ModelContext?, directory: URL) {
        self.modelContext = modelContext
        self.directory = directory
        modelContext?.autosaveEnabled = false
    }

    public init(databaseRootURL: URL) {
        try? FileManager.default.createDirectory(at: databaseRootURL, withIntermediateDirectories: true)
        self.directory = databaseRootURL
        let schema = Schema([ApprovalAuditRecordModel.self])
        let storeURL = databaseRootURL.appendingPathComponent("approval_audit.sqlite", isDirectory: false)
        let configuration = ModelConfiguration(
            schema: schema,
            url: storeURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )
        if let container = try? ModelContainer(for: schema, configurations: [configuration]) {
            self.modelContext = ModelContext(container)
            self.modelContext?.autosaveEnabled = false
        } else {
            self.modelContext = nil
        }
    }

    /// Records one decision. Failures are swallowed: auditing must never
    /// block or fail the tool execution it observes.
    public func record(
        toolCallID: String,
        toolName: String,
        conversationID: UUID,
        turnID: UUID?,
        decision: ApprovalAuditDecision,
        riskLevel: String,
        timestamp: Date = Date()
    ) {
        guard let modelContext else { return }
        modelContext.insert(ApprovalAuditRecordModel(
            id: UUID().uuidString,
            timestamp: timestamp,
            toolCallID: toolCallID,
            toolName: toolName,
            conversationID: conversationID.uuidString,
            turnID: turnID?.uuidString,
            decision: decision.rawValue,
            riskLevel: riskLevel
        ))
        trimIfNeeded()
        try? modelContext.save()
    }

    /// Most recent decisions, newest first.
    public func recentDecisions(limit: Int = 100) -> [ApprovalAuditEntry] {
        guard let modelContext else { return [] }
        let descriptor = FetchDescriptor<ApprovalAuditRecordModel>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        let models = (try? modelContext.fetch(descriptor)) ?? []
        return models.prefix(limit).map { model in
            ApprovalAuditEntry(
                timestamp: model.timestamp,
                toolName: model.toolName,
                conversationID: UUID(uuidString: model.conversationID),
                decision: ApprovalAuditDecision(rawValue: model.decision) ?? .denied,
                riskLevel: model.riskLevel
            )
        }
    }

    private func trimIfNeeded() {
        guard let modelContext else { return }
        let descriptor = FetchDescriptor<ApprovalAuditRecordModel>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        guard let models = try? modelContext.fetch(descriptor), models.count > Self.retentionLimit else {
            return
        }
        for stale in models.dropFirst(Self.retentionLimit) {
            modelContext.delete(stale)
        }
    }
}

/// Read-side entry for the audit list UI.
public struct ApprovalAuditEntry: Identifiable, Equatable, Sendable {
    public var id: Date { timestamp }
    public let timestamp: Date
    public let toolName: String
    public let conversationID: UUID?
    public let decision: ApprovalAuditDecision
    public let riskLevel: String

    public init(
        timestamp: Date,
        toolName: String,
        conversationID: UUID?,
        decision: ApprovalAuditDecision,
        riskLevel: String
    ) {
        self.timestamp = timestamp
        self.toolName = toolName
        self.conversationID = conversationID
        self.decision = decision
        self.riskLevel = riskLevel
    }
}

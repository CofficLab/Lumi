import Foundation
import SwiftData

/// Persisted approval decision for a high-risk tool call.
@Model
final class ApprovalAuditRecordModel {
    var id: String
    var timestamp: Date
    var toolCallID: String
    var toolName: String
    var conversationID: String
    var turnID: String?
    /// "approved" or "denied".
    var decision: String
    var riskLevel: String

    init(
        id: String,
        timestamp: Date,
        toolCallID: String,
        toolName: String,
        conversationID: String,
        turnID: String?,
        decision: String,
        riskLevel: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.toolCallID = toolCallID
        self.toolName = toolName
        self.conversationID = conversationID
        self.turnID = turnID
        self.decision = decision
        self.riskLevel = riskLevel
    }
}

/// Decision values stored in `ApprovalAuditRecordModel.decision`.
public enum ApprovalAuditDecision: String, Sendable {
    case approved
    case denied
}

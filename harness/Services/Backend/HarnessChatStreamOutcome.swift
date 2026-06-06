import Foundation

enum HarnessChatStreamOutcome: Equatable {
    case completed(String)
    case awaitingApproval([ToolApprovalItem], partialText: String)
}

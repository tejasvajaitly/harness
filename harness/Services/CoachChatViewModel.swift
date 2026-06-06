import Foundation
import Observation
import SwiftData
import SwiftAISDK

@Observable
@MainActor
final class CoachChatViewModel {
    private let modelContainer: ModelContainer
    private let chatClient: HarnessBackendChatClient

    private(set) var pendingApprovals: [ToolApprovalItem] = []
    private(set) var isAwaitingApproval = false

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        self.chatClient = HarnessBackendChatClient(modelContainer: modelContainer)
    }

    func streamResponse(
        to userText: String,
        onTextUpdate: @escaping @MainActor (String) -> Void
    ) async throws -> String {
        return try await finishStreaming(
            outcome: try await chatClient.streamAssistantReply(
                userText: userText,
                onTextUpdate: onTextUpdate
            )
        )
    }

    func respondToApproval(
        approvalID: String,
        approved: Bool,
        onTextUpdate: @escaping @MainActor (String) -> Void
    ) async throws -> ApprovalResponse {
        guard chatClient.hasSuspendedSession else {
            throw HarnessAssistantError.chatStreamFailed("No pending tool approval.")
        }
        let (outcome, execution) = try await chatClient.respondToApproval(
            approvalID: approvalID,
            approved: approved,
            onTextUpdate: onTextUpdate
        )
        return try buildApprovalResponse(outcome: outcome, execution: execution)
    }

    private func buildApprovalResponse(
        outcome: HarnessChatStreamOutcome,
        execution: ToolExecutionResult?
    ) throws -> ApprovalResponse {
        switch outcome {
        case .completed(let text):
            pendingApprovals = []
            isAwaitingApproval = false
            return ApprovalResponse(text: text, execution: execution, pendingApprovals: [])
        case .awaitingApproval(let items, let partialText):
            let enriched = ToolApprovalRecordResolver.enrich(items, modelContainer: modelContainer)
            pendingApprovals = enriched
            isAwaitingApproval = true
            return ApprovalResponse(
                text: Self.trimmedReply(from: partialText),
                execution: execution,
                pendingApprovals: enriched
            )
        }
    }

    private func finishStreaming(outcome: HarnessChatStreamOutcome) async throws -> String {
        try buildApprovalResponse(outcome: outcome, execution: nil).text
    }

    static func trimmedReply(from partial: String) -> String {
        partial.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validateReply(_ text: String) throws -> String {
        let message = trimmedReply(from: text)
        guard !message.isEmpty else {
            throw HarnessAssistantError.assistantReplyFailed("Assistant returned an empty reply.")
        }
        return message
    }

    static func unavailableReply(for error: Error) -> AssistantMessage {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return AssistantMessage(role: .assistant, text: description)
        }
        return AssistantMessage(role: .assistant, text: error.localizedDescription)
    }
}

struct ApprovalResponse: Equatable {
    let text: String
    let execution: ToolExecutionResult?
    let pendingApprovals: [ToolApprovalItem]
}

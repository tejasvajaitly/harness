import AISDKProvider
import Foundation
import SwiftData
import SwiftAISDK

/// Talks to the TypeScript backend (`/api/chat`) and runs approved tools on device.
@MainActor
final class HarnessBackendChatClient {
    private let modelContainer: ModelContainer
    private let transport: HarnessHTTPChatTransport
    private let chatID: String

    private var uiMessages: [UIMessage] = []
    private var suspendedMessages: [UIMessage]?
    private var suspendedMergedText = ""
    private var suspendedOnTextUpdate: (@MainActor (String) -> Void)?

    init(
        modelContainer: ModelContainer,
        transport: HarnessHTTPChatTransport? = nil,
        chatID: String? = nil
    ) {
        self.modelContainer = modelContainer
        self.transport = transport ?? HarnessHTTPChatTransport()
        self.chatID = chatID ?? HarnessAPIConfig.chatID
    }

    var hasSuspendedSession: Bool {
        suspendedMessages != nil
    }

    func streamAssistantReply(
        userText: String,
        onTextUpdate: @escaping @MainActor (String) -> Void
    ) async throws -> HarnessChatStreamOutcome {
        uiMessages.append(
            UIMessage(
                id: UUID().uuidString,
                role: .user,
                parts: [.text(TextUIPart(text: userText, state: .done))]
            )
        )
        suspendedMessages = nil
        suspendedMergedText = ""
        suspendedOnTextUpdate = nil
        return try await runChatLoop(
            messages: uiMessages,
            mergedText: "",
            onTextUpdate: onTextUpdate
        )
    }

    func respondToApproval(
        approvalID: String,
        approved: Bool,
        reason: String? = nil,
        onTextUpdate: (@MainActor (String) -> Void)? = nil
    ) async throws -> (HarnessChatStreamOutcome, ToolExecutionResult?) {
        guard var messages = suspendedMessages,
              let suspendedTextUpdate = suspendedOnTextUpdate else {
            throw HarnessAssistantError.chatStreamFailed("No pending approval session.")
        }
        let onTextUpdate = onTextUpdate ?? suspendedTextUpdate

        let mergedText = suspendedMergedText
        var executionResult: ToolExecutionResult?

        HarnessUIMessageAdapter.applyApprovalResponse(
            to: &messages,
            approvalID: approvalID,
            approved: approved,
            reason: reason
        )

        if approved, let tool = HarnessUIMessageAdapter.toolPart(in: messages, approvalID: approvalID) {
            let output = await HarnessToolExecutor.execute(
                toolName: tool.toolName,
                input: tool.input,
                modelContainer: modelContainer
            )
            executionResult = ToolExecutionResult.parse(
                approvalID: approvalID,
                toolName: tool.toolName,
                input: tool.input,
                outputJSON: output
            )
            HarnessUIMessageAdapter.applyToolOutput(
                to: &messages,
                toolCallID: tool.toolCallID,
                toolName: tool.toolName,
                input: tool.input,
                outputJSON: output,
                approval: UIToolApproval(id: approvalID, approved: true, reason: reason)
            )
        } else if !approved,
                  let tool = HarnessUIMessageAdapter.toolPart(in: messages, approvalID: approvalID) {
            executionResult = ToolExecutionResult.denied(
                approvalID: approvalID,
                summary: ToolApprovalSummary.parse(toolName: tool.toolName, input: tool.input)
            )
        }

        uiMessages = messages

        let pending = HarnessUIMessageAdapter.pendingApprovals(from: messages)
        let writeApprovals = pending.filter(\.requiresUserApproval)
        if !writeApprovals.isEmpty {
            suspendedMessages = messages
            suspendedMergedText = mergedText
            suspendedOnTextUpdate = onTextUpdate
            return (.awaitingApproval(writeApprovals, partialText: mergedText), executionResult)
        }

        for item in pending.filter({ !$0.requiresUserApproval }) {
            try await autoApproveAndExecute(
                item: item,
                messages: &messages,
                reason: "auto-approved read"
            )
        }

        suspendedMessages = nil
        suspendedMergedText = ""
        suspendedOnTextUpdate = nil
        uiMessages = messages

        let outcome = try await runChatLoop(
            messages: messages,
            mergedText: mergedText,
            onTextUpdate: onTextUpdate
        )
        return (outcome, executionResult)
    }

    private func runChatLoop(
        messages initialMessages: [UIMessage],
        mergedText initialMergedText: String,
        onTextUpdate: @escaping @MainActor (String) -> Void
    ) async throws -> HarnessChatStreamOutcome {
        var messages = initialMessages
        var mergedText = initialMergedText

        for _ in 0 ..< 8 {
            let body = try HarnessUIMessageAdapter.requestBody(chatID: chatID, messages: messages)
            let chunkStream = try await transport.streamChunks(requestBody: body)
            var pendingAutoTools: [(id: String, name: String, input: AISDKProvider.JSONValue)] = []
            var sawApprovalRequest = false

            HarnessUIMessageAdapter.ensureAssistantMessage(in: &messages)

            for try await chunk in chunkStream {
                switch chunk {
                case .textDelta(_, let delta, _):
                    mergedText += delta
                    HarnessUIMessageAdapter.applyStreamingText(to: &messages, text: mergedText)
                    onTextUpdate(mergedText)

                case .toolInputAvailable(let toolCallId, let toolName, let input, let providerExecuted, _, _, _):
                    guard providerExecuted != true else { continue }
                    HarnessUIMessageAdapter.applyToolInputAvailable(
                        to: &messages,
                        toolCallID: toolCallId,
                        toolName: toolName,
                        input: input
                    )
                    if HarnessToolExecutor.requiresApproval(toolName: toolName, input: input) {
                        continue
                    }
                    if toolName == LocalDataOperationToolHandler.toolName {
                        pendingAutoTools.append((toolCallId, toolName, input))
                    }

                case .toolApprovalRequest(let approvalId, let toolCallId):
                    HarnessUIMessageAdapter.applyApprovalRequest(
                        to: &messages,
                        approvalID: approvalId,
                        toolCallID: toolCallId
                    )
                    sawApprovalRequest = true

                case .error(let errorText):
                    throw HarnessAssistantError.chatStreamFailed(errorText)

                default:
                    break
                }
            }

            HarnessUIMessageAdapter.finalizeStreamingText(in: &messages)

            if sawApprovalRequest {
                let pending = HarnessUIMessageAdapter.pendingApprovals(from: messages)
                guard !pending.isEmpty else {
                    throw HarnessAssistantError.chatStreamFailed("Tool approval requested but no pending tools found.")
                }

                let writeApprovals = pending.filter(\.requiresUserApproval)
                let readApprovals = pending.filter { !$0.requiresUserApproval }

                for item in readApprovals {
                    try await autoApproveAndExecute(
                        item: item,
                        messages: &messages,
                        reason: "auto-approved read"
                    )
                }

                if writeApprovals.isEmpty {
                    continue
                }

                uiMessages = messages
                suspendedMessages = messages
                suspendedMergedText = mergedText
                suspendedOnTextUpdate = onTextUpdate
                return .awaitingApproval(writeApprovals, partialText: mergedText)
            }

            guard !pendingAutoTools.isEmpty else {
                uiMessages = messages
                return .completed(try CoachChatViewModel.validateReply(mergedText))
            }

            for tool in pendingAutoTools {
                let output = await HarnessToolExecutor.execute(
                    toolName: tool.name,
                    input: tool.input,
                    modelContainer: modelContainer
                )
                HarnessUIMessageAdapter.applyToolOutput(
                    to: &messages,
                    toolCallID: tool.id,
                    toolName: tool.name,
                    input: tool.input,
                    outputJSON: output
                )
            }
        }

        uiMessages = messages
        return .completed(try CoachChatViewModel.validateReply(mergedText))
    }

    private func autoApproveAndExecute(
        item: ToolApprovalItem,
        messages: inout [UIMessage],
        reason: String
    ) async throws {
        HarnessUIMessageAdapter.applyApprovalResponse(
            to: &messages,
            approvalID: item.approvalId,
            approved: true,
            reason: reason
        )
        guard let tool = HarnessUIMessageAdapter.toolPart(in: messages, approvalID: item.approvalId) else {
            return
        }
        let output = await HarnessToolExecutor.execute(
            toolName: tool.toolName,
            input: tool.input,
            modelContainer: modelContainer
        )
        HarnessUIMessageAdapter.applyToolOutput(
            to: &messages,
            toolCallID: tool.toolCallID,
            toolName: tool.toolName,
            input: tool.input,
            outputJSON: output,
            approval: UIToolApproval(id: item.approvalId, approved: true, reason: reason)
        )
    }
}

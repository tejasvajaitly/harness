import Foundation
import SwiftAISDK

/// Sends isolated prompt/response requests to the authenticated Harness backend.
@MainActor
struct HarnessBackendChatClient {
    private static let maxPromptBytes = 32_000
    private static let maxReplyBytes = 256_000
    private let transport: HarnessHTTPChatTransport

    init() {
        self.transport = HarnessHTTPChatTransport()
    }

    init(transport: HarnessHTTPChatTransport) {
        self.transport = transport
    }

    func streamPlainReply(
        userText: String,
        system: String,
        chatID: String = "harness-plan-editor"
    ) async throws -> String {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw HarnessAssistantError.chatStreamFailed("Add a plan edit instruction.")
        }
        guard trimmed.utf8.count <= Self.maxPromptBytes else {
            throw HarnessAssistantError.chatStreamFailed("That request is too long. Shorten it and try again.")
        }

        let message = UIMessage(
            id: UUID().uuidString,
            role: .user,
            parts: [.text(TextUIPart(text: trimmed, state: .done))]
        )
        let body = try HarnessUIMessageAdapter.requestBody(
            chatID: chatID,
            messages: [message],
            system: system
        )
        let chunks = try await transport.streamChunks(requestBody: body)
        var text = ""
        for try await chunk in chunks {
            switch chunk {
            case .textDelta(_, let delta, _):
                text += delta
                guard text.utf8.count <= Self.maxReplyBytes else {
                    throw HarnessAssistantError.chatStreamFailed("The assistant response was too long.")
                }
            case .error(let message):
                throw HarnessAssistantError.chatStreamFailed(message)
            default:
                break
            }
        }

        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            throw HarnessAssistantError.assistantReplyFailed("The assistant returned an empty response.")
        }
        return reply
    }
}

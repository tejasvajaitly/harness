import Foundation
import SwiftAISDK

@MainActor
enum HarnessUIMessageAdapter {
    static func requestBody(
        chatID: String,
        messages: [UIMessage],
        trigger: String = "submit-message",
        messageID: String? = nil,
        model: String? = "openai/gpt-5.6-sol",
        system: String? = nil
    ) throws -> Data {
        let payload = HarnessChatRequestPayload(
            id: chatID,
            messages: try messages.map(HarnessChatMessagePayload.init),
            trigger: trigger,
            messageId: messageID,
            model: model,
            system: system
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(payload)
    }
}

private struct HarnessChatRequestPayload: Encodable {
    let id: String
    let messages: [HarnessChatMessagePayload]
    let trigger: String
    let messageId: String?
    let model: String?
    let system: String?
}

private struct HarnessChatMessagePayload: Encodable {
    let id: String
    let role: String
    let parts: [HarnessChatMessagePartPayload]

    @MainActor
    init(message: UIMessage) throws {
        id = message.id
        role = message.role.rawValue
        parts = try message.parts.map(HarnessChatMessagePartPayload.init)
    }
}

private struct HarnessChatMessagePartPayload: Encodable {
    let type: String
    let text: String
    let state: String

    @MainActor
    init(part: UIMessagePart) throws {
        guard case .text(let textPart) = part else {
            throw HarnessAssistantError.chatStreamFailed("Only text prompts are supported.")
        }
        type = "text"
        text = textPart.text
        state = textPart.state.rawValue
    }
}

import AISDKProvider
import Foundation
import SwiftAISDK

enum HarnessUIMessageAdapter {
    static func uiMessages(from history: [AssistantMessage]) -> [UIMessage] {
        history.compactMap { message in
            guard let text = message.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                return nil
            }
            let role: UIMessageRole = message.role == .user ? .user : .assistant
            return UIMessage(
                id: message.id.uuidString,
                role: role,
                parts: [.text(TextUIPart(text: text, state: .done))]
            )
        }
    }

    static func text(from message: UIMessage) -> String {
        message.parts.compactMap { part in
            if case .text(let textPart) = part {
                return textPart.text
            }
            return nil
        }.joined()
    }

    static func requestBody(
        chatID: String,
        messages: [UIMessage],
        trigger: String = "submit-message",
        messageID: String? = nil,
        tools: [String: HarnessClientToolDefinition] = HarnessClientTools.toolsForRequest()
    ) throws -> Data {
        let payload = HarnessChatRequestPayload(
            id: chatID,
            messages: try messages.map { try HarnessChatMessagePayload(message: $0) },
            trigger: trigger,
            messageId: messageID,
            tools: tools
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(payload)
    }

    static func ensureAssistantMessage(in messages: inout [UIMessage], messageID: String? = nil) {
        if messages.last?.role == .assistant {
            return
        }
        messages.append(
            UIMessage(
                id: messageID ?? UUID().uuidString,
                role: .assistant,
                parts: []
            )
        )
    }

    static func applyStreamingText(to messages: inout [UIMessage], text: String) {
        ensureAssistantMessage(in: &messages)
        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else { return }

        var assistant = messages[lastIndex]
        if let textIndex = assistant.parts.firstIndex(where: { if case .text = $0 { return true }; return false }) {
            if case .text(var textPart) = assistant.parts[textIndex] {
                textPart.text = text
                textPart.state = .streaming
                assistant.parts[textIndex] = .text(textPart)
            }
        } else {
            assistant.parts.insert(.text(TextUIPart(text: text, state: .streaming)), at: 0)
        }
        messages[lastIndex] = assistant
    }

    static func finalizeStreamingText(in messages: inout [UIMessage]) {
        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else { return }
        var assistant = messages[lastIndex]
        for index in assistant.parts.indices {
            if case .text(var textPart) = assistant.parts[index] {
                textPart.state = .done
                assistant.parts[index] = .text(textPart)
            }
        }
        messages[lastIndex] = assistant
    }

    static func applyToolInputAvailable(
        to messages: inout [UIMessage],
        toolCallID: String,
        toolName: String,
        input: AISDKProvider.JSONValue
    ) {
        ensureAssistantMessage(in: &messages)
        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else { return }

        var assistant = messages[lastIndex]
        if let partIndex = assistant.parts.firstIndex(where: { matchesToolCallID($0, toolCallID) }) {
            updateToolPart(
                in: &assistant.parts,
                at: partIndex,
                toolName: toolName,
                toolCallID: toolCallID,
                state: .inputAvailable,
                input: input
            )
        } else {
            assistant.parts.append(
                .tool(
                    UIToolUIPart(
                        toolName: toolName,
                        toolCallId: toolCallID,
                        state: .inputAvailable,
                        input: input
                    )
                )
            )
        }
        messages[lastIndex] = assistant
    }

    static func applyApprovalRequest(
        to messages: inout [UIMessage],
        approvalID: String,
        toolCallID: String
    ) {
        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else { return }
        var assistant = messages[lastIndex]
        guard let partIndex = assistant.parts.firstIndex(where: { matchesToolCallID($0, toolCallID) }) else {
            return
        }

        updateToolPart(
            in: &assistant.parts,
            at: partIndex,
            state: .approvalRequested,
            approval: UIToolApproval(id: approvalID)
        )
        messages[lastIndex] = assistant
    }

    static func applyApprovalResponse(
        to messages: inout [UIMessage],
        approvalID: String,
        approved: Bool,
        reason: String? = nil
    ) {
        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else { return }
        var assistant = messages[lastIndex]
        guard let partIndex = assistant.parts.firstIndex(where: { matchesApprovalID($0, approvalID) }) else {
            return
        }

        if approved {
            updateToolPart(
                in: &assistant.parts,
                at: partIndex,
                state: .approvalResponded,
                approval: UIToolApproval(id: approvalID, approved: true, reason: reason)
            )
        } else {
            updateToolPart(
                in: &assistant.parts,
                at: partIndex,
                state: .outputDenied,
                approval: UIToolApproval(id: approvalID, approved: false, reason: reason)
            )
        }
        messages[lastIndex] = assistant
    }

    static func applyToolOutput(
        to messages: inout [UIMessage],
        toolCallID: String,
        toolName: String,
        input: AISDKProvider.JSONValue,
        outputJSON: String,
        approval: UIToolApproval? = nil
    ) {
        let output = (try? JSONDecoder().decode(AISDKProvider.JSONValue.self, from: Data(outputJSON.utf8))) ?? .string(outputJSON)

        guard let lastIndex = messages.lastIndex(where: { $0.role == .assistant }) else {
            return
        }

        var assistant = messages[lastIndex]
        if let partIndex = assistant.parts.firstIndex(where: { matchesToolCallID($0, toolCallID) }) {
            var resolvedApproval = approval
            if resolvedApproval == nil, case .tool(let existing) = assistant.parts[partIndex] {
                resolvedApproval = existing.approval.map {
                    UIToolApproval(id: $0.id, approved: true, reason: $0.reason)
                }
            }
            updateToolPart(
                in: &assistant.parts,
                at: partIndex,
                toolName: toolName,
                toolCallID: toolCallID,
                state: .outputAvailable,
                input: input,
                output: output,
                approval: resolvedApproval
            )
        } else {
            assistant.parts.append(
                .tool(
                    UIToolUIPart(
                        toolName: toolName,
                        toolCallId: toolCallID,
                        state: .outputAvailable,
                        input: input,
                        output: output,
                        approval: approval
                    )
                )
            )
        }
        messages[lastIndex] = assistant
    }

    static func pendingApprovals(from messages: [UIMessage]) -> [ToolApprovalItem] {
        guard let assistant = messages.last(where: { $0.role == .assistant }) else {
            return []
        }

        return assistant.parts.compactMap { part in
            guard case .tool(let toolPart) = part,
                  toolPart.state == .approvalRequested,
                  let approval = toolPart.approval,
                  let input = toolPart.input else {
                return nil
            }
            return ToolApprovalItem(
                approvalId: approval.id,
                toolCallId: toolPart.toolCallId,
                toolName: toolPart.toolName,
                input: input
            )
        }
    }

    static func toolPart(
        in messages: [UIMessage],
        approvalID: String
    ) -> (toolCallID: String, toolName: String, input: AISDKProvider.JSONValue)? {
        guard let assistant = messages.last(where: { $0.role == .assistant }) else { return nil }
        for part in assistant.parts {
            switch part {
            case .tool(let toolPart) where toolPart.approval?.id == approvalID:
                guard let input = toolPart.input else { return nil }
                return (toolPart.toolCallId, toolPart.toolName, input)
            default:
                continue
            }
        }
        return nil
    }

    // MARK: - Private helpers

    private static func matchesToolCallID(_ part: UIMessagePart, _ toolCallID: String) -> Bool {
        switch part {
        case .tool(let tool) where tool.toolCallId == toolCallID:
            return true
        case .dynamicTool(let tool) where tool.toolCallId == toolCallID:
            return true
        default:
            return false
        }
    }

    private static func matchesApprovalID(_ part: UIMessagePart, _ approvalID: String) -> Bool {
        switch part {
        case .tool(let tool) where tool.approval?.id == approvalID:
            return true
        case .dynamicTool(let tool) where tool.approval?.id == approvalID:
            return true
        default:
            return false
        }
    }

    private static func updateToolPart(
        in parts: inout [UIMessagePart],
        at index: Int,
        toolName: String? = nil,
        toolCallID: String? = nil,
        state: UIToolInvocationState? = nil,
        input: AISDKProvider.JSONValue? = nil,
        output: AISDKProvider.JSONValue? = nil,
        approval: UIToolApproval? = nil
    ) {
        switch parts[index] {
        case .tool(var tool):
            if let toolName { tool.toolName = toolName }
            if let toolCallID { tool.toolCallId = toolCallID }
            if let state { tool.state = state }
            if let input { tool.input = input }
            if let output { tool.output = output }
            if let approval { tool.approval = approval }
            parts[index] = .tool(tool)
        case .dynamicTool(var tool):
            if let toolName { tool.toolName = toolName }
            if let toolCallID { tool.toolCallId = toolCallID }
            if let state { tool.state = UIDynamicToolInvocationState(rawValue: state.rawValue) ?? tool.state }
            if let input { tool.input = input }
            if let output { tool.output = output }
            if let approval { tool.approval = approval }
            parts[index] = .dynamicTool(tool)
        default:
            break
        }
    }
}

// MARK: - Wire encoding (Vercel AI SDK UI message JSON)

private struct HarnessChatRequestPayload: Encodable {
    let id: String
    let messages: [HarnessChatMessagePayload]
    let trigger: String
    let messageId: String?
    let tools: [String: HarnessClientToolDefinition]

    enum CodingKeys: String, CodingKey {
        case id, messages, trigger, messageId, tools
    }
}

private struct HarnessChatMessagePayload: Encodable {
    let id: String
    let role: String
    let parts: [HarnessChatMessagePartPayload]

    init(message: UIMessage) throws {
        id = message.id
        role = message.role.rawValue
        parts = try message.parts.map { try HarnessChatMessagePartPayload(part: $0) }
    }
}

private struct HarnessChatToolApprovalPayload: Encodable {
    let id: String
    let approved: Bool?
    let reason: String?
}

private struct HarnessChatMessagePartPayload: Encodable {
    let type: String
    let text: String?
    let toolCallId: String?
    let toolName: String?
    let state: String?
    let input: AISDKProvider.JSONValue?
    let output: AISDKProvider.JSONValue?
    let approval: HarnessChatToolApprovalPayload?

    init(part: UIMessagePart) throws {
        switch part {
        case .text(let textPart):
            type = "text"
            text = textPart.text
            toolCallId = nil
            toolName = nil
            state = textPart.state.rawValue
            input = nil
            output = nil
            approval = nil
        case .tool(let toolPart):
            type = "tool-\(toolPart.toolName)"
            text = nil
            toolCallId = toolPart.toolCallId
            toolName = toolPart.toolName
            state = toolPart.state.rawValue
            input = toolPart.input
            output = toolPart.output
            approval = toolPart.approval.map {
                HarnessChatToolApprovalPayload(id: $0.id, approved: $0.approved, reason: $0.reason)
            }
        case .dynamicTool(let toolPart):
            type = "dynamic-tool"
            text = nil
            toolCallId = toolPart.toolCallId
            toolName = toolPart.toolName
            state = toolPart.state.rawValue
            input = toolPart.input
            output = toolPart.output
            approval = toolPart.approval.map {
                HarnessChatToolApprovalPayload(id: $0.id, approved: $0.approved, reason: $0.reason)
            }
        default:
            throw HarnessAssistantError.chatStreamFailed("Unsupported message part for API request.")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(type, forKey: .type)
        try container.encodeIfPresent(text, forKey: .text)
        try container.encodeIfPresent(toolCallId, forKey: .toolCallId)
        try container.encodeIfPresent(toolName, forKey: .toolName)
        try container.encodeIfPresent(state, forKey: .state)
        try container.encodeIfPresent(input, forKey: .input)
        try container.encodeIfPresent(output, forKey: .output)
        try container.encodeIfPresent(approval, forKey: .approval)
    }

    enum CodingKeys: String, CodingKey {
        case type, text, toolCallId, toolName, state, input, output, approval
    }
}

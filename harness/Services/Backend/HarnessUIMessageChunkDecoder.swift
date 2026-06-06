import AISDKProvider
import Foundation
import SwiftAISDK

/// Decodes SSE `data: {…}` JSON into `AnyUIMessageChunk` (Vercel AI SDK UI stream v1).
enum HarnessUIMessageChunkDecoder {
    static func decode(_ value: AISDKProvider.JSONValue) throws -> AnyUIMessageChunk {
        guard case .object(let object) = value,
              case .string(let type) = object["type"] else {
            throw HarnessAssistantError.chatStreamFailed("Invalid UI stream chunk.")
        }

        switch type {
        case "text-start":
            return .textStart(id: string(object, "id") ?? "", providerMetadata: nil)
        case "text-delta":
            return .textDelta(
                id: string(object, "id") ?? "",
                delta: string(object, "delta") ?? "",
                providerMetadata: nil
            )
        case "text-end":
            return .textEnd(id: string(object, "id") ?? "", providerMetadata: nil)

        case "reasoning-start":
            return .reasoningStart(id: string(object, "id") ?? "", providerMetadata: nil)
        case "reasoning-delta":
            return .reasoningDelta(
                id: string(object, "id") ?? "",
                delta: string(object, "delta") ?? "",
                providerMetadata: nil
            )
        case "reasoning-end":
            return .reasoningEnd(id: string(object, "id") ?? "", providerMetadata: nil)

        case "error":
            return .error(errorText: string(object, "errorText") ?? "Unknown error")

        case "tool-input-available":
            return .toolInputAvailable(
                toolCallId: string(object, "toolCallId") ?? "",
                toolName: string(object, "toolName") ?? "",
                input: object["input"] ?? .null,
                providerExecuted: bool(object, "providerExecuted"),
                providerMetadata: nil,
                dynamic: bool(object, "dynamic"),
                title: string(object, "title")
            )
        case "tool-input-start":
            return .toolInputStart(
                toolCallId: string(object, "toolCallId") ?? "",
                toolName: string(object, "toolName") ?? "",
                providerExecuted: bool(object, "providerExecuted"),
                providerMetadata: nil,
                dynamic: bool(object, "dynamic"),
                title: string(object, "title")
            )
        case "tool-input-delta":
            return .toolInputDelta(
                toolCallId: string(object, "toolCallId") ?? "",
                inputTextDelta: string(object, "inputTextDelta") ?? ""
            )
        case "tool-input-error":
            return .toolInputError(
                toolCallId: string(object, "toolCallId") ?? "",
                toolName: string(object, "toolName") ?? "",
                input: object["input"] ?? .null,
                providerExecuted: bool(object, "providerExecuted"),
                providerMetadata: nil,
                dynamic: bool(object, "dynamic"),
                errorText: string(object, "errorText") ?? "",
                title: string(object, "title")
            )
        case "tool-approval-request":
            return .toolApprovalRequest(
                approvalId: string(object, "approvalId") ?? "",
                toolCallId: string(object, "toolCallId") ?? ""
            )
        case "tool-output-available":
            return .toolOutputAvailable(
                toolCallId: string(object, "toolCallId") ?? "",
                output: object["output"] ?? .null,
                providerExecuted: bool(object, "providerExecuted"),
                providerMetadata: nil,
                dynamic: bool(object, "dynamic"),
                preliminary: bool(object, "preliminary")
            )
        case "tool-output-error":
            return .toolOutputError(
                toolCallId: string(object, "toolCallId") ?? "",
                errorText: string(object, "errorText") ?? "",
                providerExecuted: bool(object, "providerExecuted"),
                providerMetadata: nil,
                dynamic: bool(object, "dynamic")
            )
        case "tool-output-denied":
            return .toolOutputDenied(toolCallId: string(object, "toolCallId") ?? "")

        case "source-url":
            return .sourceUrl(
                sourceId: string(object, "sourceId") ?? "",
                url: string(object, "url") ?? "",
                title: string(object, "title"),
                providerMetadata: nil
            )
        case "source-document":
            return .sourceDocument(
                sourceId: string(object, "sourceId") ?? "",
                mediaType: string(object, "mediaType") ?? "",
                title: string(object, "title") ?? "",
                filename: string(object, "filename"),
                providerMetadata: nil
            )
        case "file":
            return .file(
                url: string(object, "url") ?? "",
                mediaType: string(object, "mediaType") ?? "",
                providerMetadata: nil
            )

        case "start-step":
            return .startStep
        case "finish-step":
            return .finishStep

        case "start":
            return .start(
                messageId: string(object, "messageId"),
                messageMetadata: object["messageMetadata"]
            )
        case "finish":
            let reasonRaw = string(object, "finishReason")
            let reason = reasonRaw.flatMap { FinishReason(rawValue: $0) }
            return .finish(finishReason: reason, messageMetadata: object["messageMetadata"])
        case "abort":
            return .abort(reason: string(object, "reason"))
        case "message-metadata":
            return .messageMetadata(object["messageMetadata"] ?? .null)

        default:
            if type.hasPrefix("data-") {
                let name = String(type.dropFirst("data-".count))
                return .data(
                    DataUIMessageChunk(
                        name: name,
                        id: string(object, "id"),
                        data: object["data"] ?? .null,
                        transient: bool(object, "transient")
                    )
                )
            }
            throw HarnessAssistantError.chatStreamFailed("Unsupported stream chunk type: \(type)")
        }
    }

    private static func string(_ object: [String: AISDKProvider.JSONValue], _ key: String) -> String? {
        guard case .string(let value) = object[key] else { return nil }
        return value
    }

    private static func bool(_ object: [String: AISDKProvider.JSONValue], _ key: String) -> Bool? {
        guard case .bool(let value) = object[key] else { return nil }
        return value
    }
}

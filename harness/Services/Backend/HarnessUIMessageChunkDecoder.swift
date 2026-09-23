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
            throw HarnessAssistantError.chatStreamFailed("Unsupported stream chunk type: \(type)")
        }
    }

    private static func string(_ object: [String: AISDKProvider.JSONValue], _ key: String) -> String? {
        guard case .string(let value) = object[key] else { return nil }
        return value
    }
}

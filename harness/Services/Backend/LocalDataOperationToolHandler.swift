import AISDKProvider
import Foundation
import SwiftData
import SwiftAISDK

/// Executes `data_operation` tool calls locally against SwiftData.
enum LocalDataOperationToolHandler {
    static let toolName = "data_operation"

    static func execute(input: AISDKProvider.JSONValue, modelContainer: ModelContainer) async -> String {
        guard case .object(let object) = input else {
            return failure("Tool input must be a JSON object.")
        }

        let entity = jsonString(object, "entity") ?? ""
        let operation = jsonString(object, "operation") ?? ""
        let id = jsonString(object, "id")
        let dataJSON = extractDataJSON(from: object)

        let executor = DataOperationExecutor(modelContainer: modelContainer)
        return await executor.perform(
            entity: entity,
            operation: operation,
            id: id,
            dataJSON: dataJSON
        )
    }

    private static func extractDataJSON(from object: [String: AISDKProvider.JSONValue]) -> String? {
        guard let dataValue = object["data"] else { return nil }
        switch dataValue {
        case .null:
            return nil
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .object(let fields):
            return encodeJSONValue(.object(fields))
        default:
            return encodeJSONValue(dataValue)
        }
    }

    private static func jsonString(_ object: [String: AISDKProvider.JSONValue], _ key: String) -> String? {
        guard case .string(let value) = object[key] else { return nil }
        return value
    }

    private static func encodeJSONValue(_ value: AISDKProvider.JSONValue) -> String? {
        guard let data = try? JSONEncoder().encode(value),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }

    private static func failure(_ message: String) -> String {
        DataOperationResult.failure(message).encoded()
    }
}

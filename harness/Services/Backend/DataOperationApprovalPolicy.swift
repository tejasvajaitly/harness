import AISDKProvider
import Foundation

enum DataOperationApprovalPolicy {
    static func operation(from input: AISDKProvider.JSONValue) -> String {
        guard case .object(let object) = input,
              case .string(let operation) = object["operation"] else {
            return ""
        }
        return operation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func requiresUserApproval(toolName: String, input: AISDKProvider.JSONValue) -> Bool {
        guard toolName == HarnessClientTools.dataOperationName else { return true }
        return operation(from: input) != DataOperationKind.read.rawValue
    }
}

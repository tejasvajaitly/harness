import AISDKProvider
import Foundation
import SwiftData

/// Runs `data_operation` tool calls locally against SwiftData.
enum HarnessToolExecutor {
    static func requiresApproval(toolName: String, input: AISDKProvider.JSONValue) -> Bool {
        DataOperationApprovalPolicy.requiresUserApproval(toolName: toolName, input: input)
    }

    static func execute(
        toolName: String,
        input: AISDKProvider.JSONValue,
        modelContainer: ModelContainer
    ) async -> String {
        guard toolName == LocalDataOperationToolHandler.toolName else {
            return DataOperationResult.failure("Unsupported tool: \(toolName).").encoded()
        }
        return await LocalDataOperationToolHandler.execute(input: input, modelContainer: modelContainer)
    }
}

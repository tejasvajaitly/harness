import Foundation

/// Tool definitions sent to the backend on every chat request (single source of truth).
enum HarnessClientTools {
    static let dataOperationName = LocalDataOperationToolHandler.toolName

    static func toolsForRequest() -> [String: HarnessClientToolDefinition] {
        [
            dataOperationName: HarnessClientToolDefinition(
                description: EntityRegistry.dataOperationDescription,
                inputSchema: dataOperationInputSchema,
                needsApproval: true
            ),
        ]
    }

    private static var dataOperationInputSchema: HarnessJSONSchemaObject {
        HarnessJSONSchemaObject(
            type: "object",
            properties: [
                "entity": HarnessJSONSchemaProperty(
                    type: "string",
                    description: "Target entity",
                    enumValues: DataEntityKind.allCases.map(\.rawValue)
                ),
                "operation": HarnessJSONSchemaProperty(
                    type: "string",
                    description: "create, read, update, or delete",
                    enumValues: ["create", "read", "update", "delete"]
                ),
                "id": HarnessJSONSchemaProperty(
                    type: "string",
                    description: "Record UUID for update, delete, or read-one",
                    enumValues: nil
                ),
                "data": HarnessJSONSchemaProperty(
                    type: "object",
                    description: "Fields for create/update, or read filters (e.g. name, category, equipment)",
                    enumValues: nil
                ),
            ],
            required: ["entity", "operation"]
        )
    }
}

struct HarnessClientToolDefinition: Encodable, Sendable {
    let description: String
    let inputSchema: HarnessJSONSchemaObject
    var needsApproval: Bool?

    enum CodingKeys: String, CodingKey {
        case description, inputSchema, needsApproval
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(description, forKey: .description)
        try container.encode(inputSchema, forKey: .inputSchema)
        try container.encodeIfPresent(needsApproval, forKey: .needsApproval)
    }
}

struct HarnessJSONSchemaObject: Encodable, Sendable {
    let type: String
    let properties: [String: HarnessJSONSchemaProperty]
    let required: [String]
}

struct HarnessJSONSchemaProperty: Encodable, Sendable {
    let type: String?
    let description: String?
    let enumValues: [String]?

    enum CodingKeys: String, CodingKey {
        case type, description
        case enumValues = "enum"
    }
}

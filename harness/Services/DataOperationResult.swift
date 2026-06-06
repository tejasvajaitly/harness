import Foundation

struct DataOperationResult: Sendable {
    let success: Bool
    let error: String?
    let entity: String?
    let operation: String?
    let id: String?
    let count: Int?
    let records: [[String: HarnessJSONValue]]?

    nonisolated static func failure(_ message: String, entity: String? = nil, operation: String? = nil) -> DataOperationResult {
        DataOperationResult(
            success: false,
            error: message,
            entity: entity,
            operation: operation,
            id: nil,
            count: nil,
            records: nil
        )
    }

    nonisolated static func success(
        entity: String,
        operation: String,
        id: String? = nil,
        records: [[String: HarnessJSONValue]]? = nil
    ) -> DataOperationResult {
        DataOperationResult(
            success: true,
            error: nil,
            entity: entity,
            operation: operation,
            id: id,
            count: records?.count,
            records: records
        )
    }

    nonisolated func encoded() -> String {
        DataOperationResultEncoding.encode(self)
    }
}

private enum DataOperationResultEncoding: Sendable {
    nonisolated static func encode(_ result: DataOperationResult) -> String {
        var object: [String: Any] = ["success": result.success]
        if let error = result.error { object["error"] = error }
        if let entity = result.entity { object["entity"] = entity }
        if let operation = result.operation { object["operation"] = operation }
        if let id = result.id { object["id"] = id }
        if let count = result.count { object["count"] = count }
        if let records = result.records {
            object["records"] = records.map { record in
                record.mapValues { jsonValueToAny($0) }
            }
        }
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{\"success\":false,\"error\":\"Failed to encode tool result.\"}"
        }
        return text
    }

    nonisolated private static func jsonValueToAny(_ value: HarnessJSONValue) -> Any {
        switch value {
        case .string(let text): return text
        case .int(let number): return number
        case .double(let number): return number
        case .bool(let flag): return flag
        case .null: return NSNull()
        }
    }
}

/// JSON-safe value for SwiftData tool responses (local executor).
enum HarnessJSONValue: Codable, Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    nonisolated var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    nonisolated var intValue: Int? {
        switch self {
        case .int(let value):
            return value
        case .double(let value):
            return Int(value)
        case .string(let value):
            return Int(value)
        default:
            return nil
        }
    }

    nonisolated var doubleValue: Double? {
        switch self {
        case .double(let value):
            return value
        case .int(let value):
            return Double(value)
        case .string(let value):
            return Double(value)
        default:
            return nil
        }
    }
}

enum DataPayloadParser {
    nonisolated static func parseObject(_ json: String?) throws -> [String: HarnessJSONValue] {
        guard let json, !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [:]
        }
        guard let data = json.data(using: .utf8) else {
            throw DataOperationValidationError.invalidData("data is not valid UTF-8 JSON.")
        }
        let object = try JSONDecoder().decode([String: HarnessJSONValue].self, from: data)
        return object
    }
}

enum DataOperationValidationError: LocalizedError, Sendable {
    case invalidEntity(String)
    case invalidOperation(String)
    case missingID(operation: String)
    case unexpectedID(operation: String)
    case missingData(operation: String)
    case invalidData(String)
    case notFound(entity: String, id: String)

    nonisolated var errorDescription: String? {
        switch self {
        case .invalidEntity(let name):
            return "Unknown entity '\(name)'. Use: \(EntityRegistry.entityNames)."
        case .invalidOperation(let name):
            return "Unknown operation '\(name)'. Use: create, read, update, delete."
        case .missingID(let operation):
            return "id is required for \(operation)."
        case .unexpectedID(let operation):
            return "id must be omitted for \(operation)."
        case .missingData(let operation):
            return "data JSON is required for \(operation)."
        case .invalidData(let message):
            return message
        case .notFound(let entity, let id):
            return "No \(entity) found with id \(id)."
        }
    }
}

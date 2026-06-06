import AISDKProvider
import Foundation
import SwiftData

struct ToolApprovalItem: Identifiable, Equatable {
    var id: String { approvalId }

    let approvalId: String
    let toolCallId: String
    let toolName: String
    let input: AISDKProvider.JSONValue
    let summary: ToolApprovalSummary

    /// Single source of truth for card copy (pending, processing, completed).
    var display: ToolApprovalDisplayParser.Labels {
        summary.display
    }

    var requiresUserApproval: Bool {
        summary.requiresUserApproval
    }

    init(
        approvalId: String,
        toolCallId: String,
        toolName: String,
        input: AISDKProvider.JSONValue,
        summary: ToolApprovalSummary? = nil
    ) {
        self.approvalId = approvalId
        self.toolCallId = toolCallId
        self.toolName = toolName
        self.input = input
        self.summary = summary ?? ToolApprovalSummary.parse(toolName: toolName, input: input)
    }
}

enum ToolApprovalSummary: Equatable {
    case dataOperation(
        entity: String,
        operation: String,
        recordId: String?,
        display: ToolApprovalDisplayParser.Labels
    )
    case unknown(toolName: String)

    var display: ToolApprovalDisplayParser.Labels {
        switch self {
        case .dataOperation(_, _, _, let display):
            return display
        case .unknown(let toolName):
            let friendly = toolName.replacingOccurrences(of: "_", with: " ")
            return ToolApprovalDisplayParser.Labels(kind: "Action", title: friendly, detail: nil)
        }
    }

    var requiresUserApproval: Bool {
        switch self {
        case .dataOperation(_, let operation, _, _):
            return operation.lowercased() != DataOperationKind.read.rawValue
        case .unknown:
            return true
        }
    }

    static func parse(toolName: String, input: AISDKProvider.JSONValue) -> ToolApprovalSummary {
        let labels = ToolApprovalDisplayParser.labels(toolName: toolName, input: input)

        guard toolName == HarnessClientTools.dataOperationName,
              let root = normalizedRoot(input) else {
            return .unknown(toolName: toolName)
        }

        return .dataOperation(
            entity: string(root, "entity") ?? "record",
            operation: string(root, "operation") ?? "create",
            recordId: string(root, "id"),
            display: labels
        )
    }

    private static func normalizedRoot(_ input: AISDKProvider.JSONValue) -> [String: AISDKProvider.JSONValue]? {
        switch input {
        case .object(let object):
            return object
        case .string(let text):
            guard let data = text.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return nil
            }
            return json.compactMapValues { value -> AISDKProvider.JSONValue? in
                if let stringValue = value as? String { return .string(stringValue) }
                if let number = value as? NSNumber { return .number(number.doubleValue) }
                if let flag = value as? Bool { return .bool(flag) }
                return nil
            }
        default:
            return nil
        }
    }

    private static func string(_ object: [String: AISDKProvider.JSONValue], _ key: String) -> String? {
        guard case .string(let value) = object[key], !value.isEmpty else { return nil }
        return value
    }

    func replacingDisplay(_ labels: ToolApprovalDisplayParser.Labels) -> ToolApprovalSummary {
        switch self {
        case .dataOperation(let entity, let operation, let recordId, _):
            return .dataOperation(entity: entity, operation: operation, recordId: recordId, display: labels)
        case .unknown(let toolName):
            return .unknown(toolName: toolName)
        }
    }
}

extension ToolApprovalItem {
    func withDisplay(_ labels: ToolApprovalDisplayParser.Labels) -> ToolApprovalItem {
        ToolApprovalItem(
            approvalId: approvalId,
            toolCallId: toolCallId,
            toolName: toolName,
            input: input,
            summary: summary.replacingDisplay(labels)
        )
    }
}

// MARK: - Display parsing

/// Human-readable labels for tool approval cards — never shows raw JSON.
enum ToolApprovalDisplayParser: Sendable {
    struct Labels: Equatable, Sendable {
        let kind: String
        let title: String
        let detail: String?
    }

    nonisolated static func labels(toolName: String, input: AISDKProvider.JSONValue) -> Labels {
        guard toolName == "data_operation",
              let parsed = parseOperation(input) else {
            return Labels(kind: "Action", title: "Confirm action", detail: nil)
        }
        return Labels(
            kind: parsed.kindLabel,
            title: sanitizeTitle(parsed.title, kindFallback: parsed.kindLabel),
            detail: sanitizeDetail(parsed.detail)
        )
    }

    private struct ParsedOperation: Equatable, Sendable {
        let entity: String
        let operation: String
        let recordId: String?
        let kindLabel: String
        let title: String
        let detail: String?
    }

    nonisolated private static func parseOperation(_ input: AISDKProvider.JSONValue) -> ParsedOperation? {
        guard let root = normalizedObject(input) else { return nil }

        let entity = scalarString(root["entity"]) ?? "record"
        let operation = scalarString(root["operation"]) ?? "create"
        let recordId = scalarString(root["id"])
        let data = mergedDataFields(root: root)
        let kind = ToolApprovalSummaryFormatting.kindLabel(entity: entity, operation: operation)
        let (title, detail) = titleAndDetail(
            entity: entity,
            operation: operation,
            recordId: recordId,
            data: data
        )

        return ParsedOperation(
            entity: entity,
            operation: operation,
            recordId: recordId,
            kindLabel: kind,
            title: title,
            detail: detail
        )
    }

    nonisolated private static func sanitizeTitle(_ title: String, kindFallback: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return kindFallback }
        if looksLikeJSON(trimmed) {
            return extractDisplayName(from: trimmed) ?? kindFallback
        }
        return trimmed
    }

    nonisolated private static func sanitizeDetail(_ detail: String?) -> String? {
        guard let detail else { return nil }
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !looksLikeJSON(trimmed) else { return nil }
        return trimmed
    }

    nonisolated private static func extractDisplayName(from jsonText: String) -> String? {
        guard let object = parseJSONObject(jsonText) else { return nil }
        if let name = object["name"], !name.isEmpty { return name }
        if let reps = object["reps"],
           let weight = object["weightKg"] ?? object["weight"],
           !reps.isEmpty {
            return "\(reps) × \(weight) kg"
        }
        return nil
    }

    nonisolated private static func titleAndDetail(
        entity: String,
        operation: String,
        recordId: String?,
        data: [String: String]
    ) -> (String, String?) {
        if let name = scalarField(data["name"]), !name.isEmpty {
            let detail = [data["category"], data["equipment"], data["notes"]]
                .compactMap { scalarField($0) }
                .joined(separator: " · ")
                .nilIfEmpty
            return (name, detail)
        }

        if let reps = scalarField(data["reps"]),
           let weight = scalarField(data["weightKg"]) ?? scalarField(data["weight"]),
           !reps.isEmpty {
            let title = "\(reps) × \(weight) kg"
            var parts: [String] = []
            if let setNumber = scalarField(data["setNumber"]) { parts.append("Set \(setNumber)") }
            if let rpe = scalarField(data["rpe"]) { parts.append("RPE \(rpe)") }
            if let comment = scalarField(data["userComment"]) ?? scalarField(data["comment"]) {
                parts.append(comment)
            }
            return (title, parts.nilIfEmpty?.joined(separator: " · "))
        }

        let op = operation.lowercased()
        if op == DataOperationKind.delete.rawValue, let recordId {
            return (ToolApprovalSummaryFormatting.shortRecordID(recordId), nil)
        }

        if let recordId, op != DataOperationKind.create.rawValue {
            return (ToolApprovalSummaryFormatting.shortRecordID(recordId), safeDetail(from: data))
        }

        return (ToolApprovalSummaryFormatting.kindLabel(entity: entity, operation: operation), safeDetail(from: data))
    }

    nonisolated private static func safeDetail(from data: [String: String]) -> String? {
        let text = data
            .filter { $0.key != "name" && $0.key != "entity" && $0.key != "operation" && $0.key != "id" }
            .sorted { $0.key < $1.key }
            .compactMap { key, value -> String? in
                guard let cleaned = scalarField(value), !looksLikeJSON(cleaned) else { return nil }
                return "\(key): \(cleaned)"
            }
            .joined(separator: " · ")
        return text.nilIfEmpty
    }

    nonisolated private static func mergedDataFields(root: [String: AISDKProvider.JSONValue]) -> [String: String] {
        var data = flattenValue(root["data"])
        let passthroughKeys = [
            "name", "category", "equipment", "notes", "reps", "weightKg", "weight",
            "setNumber", "rpe", "userComment", "comment", "status", "workoutPlanId",
        ]
        for key in passthroughKeys where data[key] == nil {
            if let value = scalarString(root[key]) {
                data[key] = value
            }
        }
        return data
    }

    nonisolated private static func flattenValue(_ value: AISDKProvider.JSONValue?) -> [String: String] {
        guard let value else { return [:] }
        switch value {
        case .object(let fields):
            return flattenObject(fields)
        case .string(let text):
            if let object = parseJSONObject(text) {
                return object
            }
            return [:]
        default:
            return [:]
        }
    }

    nonisolated private static func flattenObject(_ fields: [String: AISDKProvider.JSONValue]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in fields {
            switch value {
            case .object(let nested):
                for (nestedKey, nestedValue) in nested {
                    if let scalar = scalarString(nestedValue) {
                        result[nestedKey] = scalar
                    }
                }
            case .string(let text) where looksLikeJSON(text):
                if let nested = parseJSONObject(text) {
                    for (nestedKey, nestedValue) in nested {
                        result[nestedKey] = nestedValue
                    }
                } else if let scalar = scalarString(value) {
                    result[key] = scalar
                }
            default:
                if let scalar = scalarString(value) {
                    result[key] = scalar
                }
            }
        }
        return result
    }

    nonisolated private static func normalizedObject(_ input: AISDKProvider.JSONValue) -> [String: AISDKProvider.JSONValue]? {
        switch input {
        case .object(let object):
            return object
        case .string(let text):
            guard let dict = parseJSONObject(text) else { return nil }
            return dict.mapValues { .string($0) }
        default:
            return nil
        }
    }

    nonisolated private static func parseJSONObject(_ text: String) -> [String: String]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains("{"),
              let data = trimmed.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let dict = json as? [String: Any] else {
            return nil
        }
        return flattenAnyDictionary(dict)
    }

    nonisolated private static func flattenAnyDictionary(_ dict: [String: Any]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in dict {
            switch value {
            case let stringValue as String where !stringValue.isEmpty:
                if key == "data", looksLikeJSON(stringValue), let nested = parseJSONObject(stringValue) {
                    for (nestedKey, nestedValue) in nested { result[nestedKey] = nestedValue }
                } else {
                    result[key] = stringValue
                }
            case let number as NSNumber:
                result[key] = number.stringValue
            case let flag as Bool:
                result[key] = flag ? "true" : "false"
            case let nested as [String: Any]:
                if key == "data" {
                    for (nestedKey, nestedValue) in nested {
                        if let stringValue = nestedValue as? String { result[nestedKey] = stringValue }
                        else if let number = nestedValue as? NSNumber { result[nestedKey] = number.stringValue }
                    }
                } else if key == "name", let stringValue = nested["name"] as? String {
                    result["name"] = stringValue
                }
            default:
                break
            }
        }
        return result
    }

    nonisolated private static func scalarString(_ value: AISDKProvider.JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text): return text
        case .number(let number):
            return number.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f", number)
                : String(number)
        case .bool(let flag): return flag ? "true" : "false"
        case .null: return nil
        default: return nil
        }
    }

    nonisolated private static func scalarField(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if looksLikeJSON(trimmed) {
            return extractDisplayName(from: trimmed)
        }
        return trimmed
    }

    nonisolated private static func looksLikeJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.contains("{") && trimmed.contains("}")
    }
}

// MARK: - Record name resolution

/// Resolves record IDs to human-readable titles from the local SwiftData store.
enum ToolApprovalRecordResolver {
    struct ResolvedRecord: Equatable {
        let title: String
        let detail: String?
    }

    static func labels(for item: ToolApprovalItem, context: ModelContext) -> ToolApprovalDisplayParser.Labels {
        let base = item.display
        guard case .dataOperation(let entity, _, let recordId, _) = item.summary,
              let recordId,
              let uuid = UUID(uuidString: recordId),
              shouldReplaceTitle(base.title, recordId: recordId),
              let resolved = lookup(entity: entity, id: uuid, context: context) else {
            return base
        }
        return ToolApprovalDisplayParser.Labels(
            kind: base.kind,
            title: resolved.title,
            detail: resolved.detail ?? base.detail
        )
    }

    static func enrich(_ items: [ToolApprovalItem], modelContainer: ModelContainer) -> [ToolApprovalItem] {
        let context = ModelContext(modelContainer)
        return items.map { item in
            let labels = labels(for: item, context: context)
            guard labels != item.display else { return item }
            return item.withDisplay(labels)
        }
    }

    private static func shouldReplaceTitle(_ title: String, recordId: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if trimmed == recordId { return true }
        if trimmed == ToolApprovalSummaryFormatting.shortRecordID(recordId) { return true }
        if UUID(uuidString: trimmed) != nil { return true }
        let idPrefix = recordId.lowercased()
        let titlePrefix = trimmed
            .replacingOccurrences(of: "…", with: "")
            .lowercased()
        if titlePrefix.count >= 6, idPrefix.hasPrefix(titlePrefix) { return true }
        return false
    }

    private static func lookup(entity: String, id: UUID, context: ModelContext) -> ResolvedRecord? {
        guard let kind = DataEntityKind.resolve(entity) else { return nil }
        switch kind {
        case .exercise:
            guard let record = fetchExercise(id: id, context: context) else { return nil }
            var detailParts = [record.category]
            if let equipment = record.equipment?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                detailParts.append(equipment)
            }
            let detail = detailParts.joined(separator: " · ").nilIfEmpty
            return ResolvedRecord(title: record.name, detail: detail)

        case .workoutPlan:
            guard let record = fetchWorkoutPlan(id: id, context: context) else { return nil }
            return ResolvedRecord(title: record.name, detail: record.notes?.nilIfEmpty)

        case .workoutSession:
            guard let record = fetchWorkoutSession(id: id, context: context) else { return nil }
            if let planName = record.sourcePlan?.name, !planName.isEmpty {
                return ResolvedRecord(title: planName, detail: sessionDateLine(record.startedAt))
            }
            return ResolvedRecord(title: sessionDateLine(record.startedAt), detail: record.status.nilIfEmpty)

        case .sessionExercise:
            guard let record = fetchSessionExercise(id: id, context: context) else { return nil }
            let name = record.exercise?.name ?? "Exercise"
            var detailParts: [String] = []
            if let plan = record.plan?.name { detailParts.append(plan) }
            if let range = record.targetRepRange?.nilIfEmpty { detailParts.append(range) }
            return ResolvedRecord(title: name, detail: detailParts.nilIfEmpty?.joined(separator: " · "))

        case .set:
            guard let record = fetchSet(id: id, context: context) else { return nil }
            let title = "\(record.reps) × \(formatWeight(record.weightKg)) kg"
            var detailParts: [String] = []
            if let exerciseName = record.sessionExercise?.exercise?.name {
                detailParts.append(exerciseName)
            }
            detailParts.append("Set \(record.setNumber)")
            if let rpe = record.rpe { detailParts.append("RPE \(formatWeight(rpe))") }
            return ResolvedRecord(title: title, detail: detailParts.joined(separator: " · ").nilIfEmpty)
        }
    }

    private static func sessionDateLine(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private static func formatWeight(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(value)
    }

    private static func fetchExercise(id: UUID, context: ModelContext) -> Exercise? {
        let descriptor = FetchDescriptor<Exercise>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private static func fetchWorkoutPlan(id: UUID, context: ModelContext) -> WorkoutPlan? {
        let descriptor = FetchDescriptor<WorkoutPlan>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private static func fetchWorkoutSession(id: UUID, context: ModelContext) -> WorkoutSession? {
        let descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private static func fetchSessionExercise(id: UUID, context: ModelContext) -> SessionExercise? {
        let descriptor = FetchDescriptor<SessionExercise>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private static func fetchSet(id: UUID, context: ModelContext) -> WorkoutSet? {
        let descriptor = FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension Array where Element == String {
    var nilIfEmpty: [String]? {
        isEmpty ? nil : self
    }
}

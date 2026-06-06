import Foundation

enum ToolApprovalSummaryFormatting: Sendable {
    nonisolated static func kindLabel(entity: String, operation: String) -> String {
        let entityKey = entity.lowercased()
        let op = operation.lowercased()

        switch (op, entityKey) {
        case (DataOperationKind.create.rawValue, "exercise"):
            return "New exercise"
        case (DataOperationKind.update.rawValue, "exercise"):
            return "Update exercise"
        case (DataOperationKind.delete.rawValue, "exercise"):
            return "Delete exercise"
        case (DataOperationKind.create.rawValue, "workoutplan"):
            return "New workout plan"
        case (DataOperationKind.update.rawValue, "workoutplan"):
            return "Update workout plan"
        case (DataOperationKind.delete.rawValue, "workoutplan"):
            return "Delete workout plan"
        case (DataOperationKind.create.rawValue, "workoutsession"):
            return "New session"
        case (DataOperationKind.update.rawValue, "workoutsession"):
            return "Update session"
        case (DataOperationKind.delete.rawValue, "workoutsession"):
            return "Delete session"
        case (DataOperationKind.create.rawValue, "set"):
            return "Log set"
        case (DataOperationKind.update.rawValue, "set"):
            return "Update set"
        case (DataOperationKind.delete.rawValue, "set"):
            return "Delete set"
        default:
            return "\(operation.capitalized) \(entityLabel(entity))"
        }
    }

    nonisolated static func primaryLine(
        entity: String,
        operation: String,
        recordId: String?,
        preview: String?
    ) -> String {
        if let name = primaryName(from: preview) {
            return name
        }
        if let repsLine = repsWeightLine(from: preview) {
            return repsLine
        }
        if let recordId, operation.lowercased() != DataOperationKind.create.rawValue {
            return shortRecordID(recordId)
        }
        return "\(operation.capitalized) \(entityLabel(entity))"
    }

    nonisolated static func detailLine(preview: String?, recordId: String?) -> String? {
        guard let preview, !preview.isEmpty else {
            guard let recordId else { return nil }
            return shortRecordID(recordId)
        }
        let withoutName = stripField(named: "name", from: preview)
        if let withoutName, !withoutName.isEmpty {
            return withoutName
        }
        if let recordId {
            return shortRecordID(recordId)
        }
        return nil
    }

    nonisolated static func primaryName(from preview: String?) -> String? {
        field(named: "name", in: preview)
    }

    nonisolated static func entityLabel(_ entity: String) -> String {
        switch entity.lowercased() {
        case "exercise": return "exercise"
        case "workoutplan": return "workout plan"
        case "workoutsession": return "session"
        case "sessionexercise": return "exercise block"
        case "set": return "set"
        default: return entity
        }
    }

    nonisolated static func shortRecordID(_ value: String) -> String {
        guard value.count > 10 else { return value }
        return String(value.prefix(8)) + "…"
    }

    nonisolated private static func repsWeightLine(from preview: String?) -> String? {
        guard let preview,
              let reps = field(named: "reps", in: preview),
              let weight = field(named: "weightKg", in: preview) ?? field(named: "weight", in: preview) else {
            return nil
        }
        return "\(reps) × \(weight) kg"
    }

    nonisolated private static func field(named name: String, in preview: String?) -> String? {
        guard let preview else { return nil }
        for part in preview.split(separator: "·").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            let prefix = "\(name):"
            if part.hasPrefix(prefix) {
                return String(part.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    nonisolated private static func stripField(named name: String, from preview: String) -> String? {
        let parts = preview
            .split(separator: "·")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("\(name):") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

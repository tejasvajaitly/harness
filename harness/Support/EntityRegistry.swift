import Foundation

enum DataEntityKind: String, CaseIterable, Sendable {
    case exercise
    case workoutPlan
    case workoutSession
    case sessionExercise
    case set

    nonisolated static func resolve(_ raw: String) -> DataEntityKind? {
        let key = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")

        switch key {
        case "exercise", "exercises":
            return .exercise
        case "workoutplan", "workout_plan", "plan", "plans", "routine", "routines", "template":
            return .workoutPlan
        case "workoutsession", "workout_session", "workout", "session", "sessions":
            return .workoutSession
        case "sessionexercise", "session_exercise", "sessionexercises":
            return .sessionExercise
        case "set", "sets", "workoutset", "workout_set":
            return .set
        // Legacy aliases (older builds / prompts)
        case "exerciseblock", "exercise_block", "block", "blocks",
             "workoutplanitem", "workout_plan_item", "planitem", "plan_item":
            return .sessionExercise
        case "setlog", "set_log", "log", "setlogs":
            return .set
        default:
            return DataEntityKind(rawValue: key)
        }
    }
}

enum DataOperationKind: String, CaseIterable, Sendable {
    case create
    case read
    case update
    case delete

    nonisolated static func resolve(_ raw: String) -> DataOperationKind? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return DataOperationKind(rawValue: key)
    }
}

enum EntityRegistry {
    nonisolated static var entityNames: String {
        DataEntityKind.allCases.map(\.rawValue).joined(separator: ", ")
    }

    static let dataOperationDescription = """
    Create, read, update, or delete gym records. Writes require user approval before saving.

    Entities: \(entityNames)
    Operations: create, read, update, delete
    Parameters: entity, operation, id (update/delete/read-one), data (object of fields)
    Read filters: nameContains (exercise, workoutPlan); workoutPlanId; workoutSessionId (sessionExercise); sessionExerciseId (set).
    """

    static let toolDescription = dataOperationDescription
}

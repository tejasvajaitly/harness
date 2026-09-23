import Foundation
import SwiftData

@main
struct BackupRoundTripCheck {
    @MainActor
    static func main() throws {
        let schema = Schema([
            Exercise.self, OnboardingState.self, WorkoutRoutineDay.self, WorkoutRoutineExercise.self,
            WorkoutSession.self, SessionExercise.self, WorkoutSet.self,
        ])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let context = ModelContext(container)
        let exercise = Exercise(
            name: "Low Pulley Single-Arm Wrist Curl with D-Handle",
            category: "forearms",
            equipment: "cable",
            setupNotes: "Pulley at the bottom; curl the wrist inward."
        )
        let day = WorkoutRoutineDay(title: "Pull", sortOrder: 0)
        let routineExercise = WorkoutRoutineExercise(routineDay: day, exercise: exercise, sortOrder: 0, plannedName: exercise.name)
        let session = WorkoutSession(status: "completed", title: "Pull")
        let sessionExercise = SessionExercise(session: session, exercise: exercise, startedAt: .now, completedAt: .now)
        let set = WorkoutSet(sessionExercise: sessionExercise, setNumber: 1, reps: 12, weightLb: 25)
        context.insert(exercise)
        context.insert(day)
        context.insert(routineExercise)
        context.insert(session)
        context.insert(sessionExercise)
        context.insert(set)
        context.insert(OnboardingState(isCompleted: true, completedAt: .now))
        try context.save()

        let encoded = try HarnessBackup.make(from: context).encoded()
        try HarnessBackup.decoded(from: encoded).restore(in: context)

        let restoredExercises = try context.fetch(FetchDescriptor<Exercise>())
        let restoredRoutineExercises = try context.fetch(FetchDescriptor<WorkoutRoutineExercise>())
        let restoredSessions = try context.fetch(FetchDescriptor<WorkoutSession>())
        let restoredSets = try context.fetch(FetchDescriptor<WorkoutSet>())
        guard restoredExercises.count == 1,
              restoredExercises[0].setupNotes == "Pulley at the bottom; curl the wrist inward.",
              restoredRoutineExercises.first?.routineDay?.title == "Pull",
              restoredRoutineExercises.first?.exercise?.id == restoredExercises[0].id,
              restoredSessions.first?.sessionExercises.first?.exercise?.id == restoredExercises[0].id,
              restoredSets.first?.sessionExercise?.session?.id == restoredSessions[0].id,
              restoredSets.first?.weightLb == 25 else {
            throw CheckError.roundTripMismatch
        }

        var invalidJSON = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        invalidJSON["formatVersion"] = 999
        do {
            _ = try HarnessBackup.decoded(from: JSONSerialization.data(withJSONObject: invalidJSON))
            throw CheckError.invalidBackupAccepted
        } catch HarnessBackup.BackupError.unsupportedVersion(999) {}

        var brokenJSON = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        var sets = brokenJSON["sets"] as! [[String: Any]]
        sets[0]["sessionExerciseID"] = UUID().uuidString
        brokenJSON["sets"] = sets
        do {
            _ = try HarnessBackup.decoded(from: JSONSerialization.data(withJSONObject: brokenJSON))
            throw CheckError.invalidBackupAccepted
        } catch HarnessBackup.BackupError.brokenRelationship {}

        print("Backup round-trip check passed.")
    }

    enum CheckError: Error {
        case roundTripMismatch
        case invalidBackupAccepted
    }
}

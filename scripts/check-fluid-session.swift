import Foundation
import SwiftData

struct WorkoutExercisePlan: Sendable {
    let exerciseId: UUID
    let exerciseName: String
}

struct WorkoutSessionPlan: Sendable {
    let title: String
    let exercises: [WorkoutExercisePlan]
}

@main
struct FluidSessionCheck {
    @MainActor
    static func main() throws {
        let schema = Schema([
            Exercise.self,
            WorkoutRoutineDay.self,
            WorkoutRoutineExercise.self,
            WorkoutSession.self,
            SessionExercise.self,
            WorkoutSet.self,
        ])
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appending(path: "session.store")

        var container: ModelContainer? = try makeContainer(schema: schema, url: storeURL)
        var context = ModelContext(container!)
        let press = Exercise(name: "Chest Press")
        let row = Exercise(name: "Seated Row")
        context.insert(press)
        context.insert(row)
        try context.save()

        let plan = WorkoutSessionPlan(
            title: "Upper",
            exercises: [
                WorkoutExercisePlan(exerciseId: press.id, exerciseName: press.name),
                WorkoutExercisePlan(exerciseId: row.id, exerciseName: row.name),
            ]
        )
        let session = try HarnessWorkoutSessionLifecycle.startSession(plan: plan, in: context)
        precondition(session.sessionExercises.count == 2)
        let firstExercise = session.sessionExercises.sorted { $0.sortOrder < $1.sortOrder }[0]
        firstExercise.startedAt = .now
        context.insert(WorkoutSet(sessionExercise: firstExercise, setNumber: 1, reps: 8, weightLb: 100))
        try context.save()
        let sessionID = session.id

        container = nil
        container = try makeContainer(schema: schema, url: storeURL)
        context = ModelContext(container!)
        let reopened = try context.fetch(FetchDescriptor<WorkoutSession>()).first { $0.id == sessionID }
        precondition(reopened?.status == "inProgress")
        precondition(reopened?.sessionExercises.flatMap(\.sets).count == 1)
        precondition(reopened?.sessionExercises.flatMap(\.sets).first?.weightLb == 100)

        let resumed = try HarnessWorkoutSessionLifecycle.startSession(plan: plan, in: context)
        precondition(resumed.id == sessionID)
        let activeAfterReopen = try context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "inProgress" }))
        precondition(activeAfterReopen.count == 1)

        try HarnessWorkoutSessionLifecycle.endSession(resumed, in: context)
        precondition(resumed.status == "completed" && resumed.endedAt != nil)
        let didResume = try HarnessWorkoutSessionLifecycle.resumeSession(resumed, in: context)
        precondition(didResume)
        precondition(resumed.status == "inProgress" && resumed.endedAt == nil)
        let activeAfterResume = try context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.status == "inProgress" }))
        precondition(activeAfterResume.count == 1)

        try HarnessWorkoutSessionLifecycle.endSession(resumed, in: context)
        let nextSession = try HarnessWorkoutSessionLifecycle.startSession(plan: plan, in: context)
        precondition(nextSession.id != resumed.id)
        let resumedWhileAnotherIsActive = try HarnessWorkoutSessionLifecycle.resumeSession(resumed, in: context)
        precondition(!resumedWhileAnotherIsActive)
        print("Fluid session persistence check passed.")
    }

    private static func makeContainer(schema: Schema, url: URL) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration("FluidSessionCheck", schema: schema, url: url)]
        )
    }
}

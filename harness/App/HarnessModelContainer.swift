import SwiftData

enum HarnessModelContainer {
    static let schema = Schema([
        Exercise.self,
        WorkoutPlan.self,
        WorkoutSession.self,
        SessionExercise.self,
        WorkoutSet.self,
    ])

    static func make(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

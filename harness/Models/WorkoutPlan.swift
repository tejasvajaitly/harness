import Foundation
import SwiftData

/// Reusable template: exercises for one training day (e.g. "Push Day").
@Model
final class WorkoutPlan {
    @Attribute(.unique) var id: UUID
    var name: String
    var notes: String?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \SessionExercise.plan)
    var sessionExercises: [SessionExercise] = []

    @Relationship(deleteRule: .nullify, inverse: \WorkoutSession.sourcePlan)
    var sessions: [WorkoutSession] = []

    init(
        id: UUID = UUID(),
        name: String,
        notes: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.createdAt = createdAt
    }
}

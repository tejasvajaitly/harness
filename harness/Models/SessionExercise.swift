import Foundation
import SwiftData

/// One exercise performed during a session.
@Model
final class SessionExercise {
    @Attribute(.unique) var id: UUID
    var sortOrder: Int
    /// When the user started this exercise (drives the active timer).
    var startedAt: Date?
    var completedAt: Date?

    var session: WorkoutSession?
    var exercise: Exercise?

    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.sessionExercise)
    var sets: [WorkoutSet] = []

    init(
        id: UUID = UUID(),
        session: WorkoutSession? = nil,
        exercise: Exercise? = nil,
        sortOrder: Int = 0,
        startedAt: Date? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.session = session
        self.exercise = exercise
        self.sortOrder = sortOrder
        self.startedAt = startedAt
        self.completedAt = completedAt
    }
}

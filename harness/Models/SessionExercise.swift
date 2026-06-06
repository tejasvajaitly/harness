import Foundation
import SwiftData

/// One exercise slot on a workout plan or a live workout session.
@Model
final class SessionExercise {
    @Attribute(.unique) var id: UUID
    var targetSets: Int?
    var targetRepRange: String?
    var sortOrder: Int

    var plan: WorkoutPlan?
    var session: WorkoutSession?
    var exercise: Exercise?

    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.sessionExercise)
    var sets: [WorkoutSet] = []

    init(
        id: UUID = UUID(),
        plan: WorkoutPlan? = nil,
        session: WorkoutSession? = nil,
        exercise: Exercise? = nil,
        targetSets: Int? = nil,
        targetRepRange: String? = nil,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.plan = plan
        self.session = session
        self.exercise = exercise
        self.targetSets = targetSets
        self.targetRepRange = targetRepRange
        self.sortOrder = sortOrder
    }
}

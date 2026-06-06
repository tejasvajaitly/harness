import Foundation
import SwiftData

/// An actual gym visit.
@Model
final class WorkoutSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var status: String
    var notes: String?

    var sourcePlan: WorkoutPlan?

    @Relationship(deleteRule: .cascade, inverse: \SessionExercise.session)
    var sessionExercises: [SessionExercise] = []

    init(
        id: UUID = UUID(),
        startedAt: Date = .now,
        status: String = "inProgress",
        notes: String? = nil,
        sourcePlan: WorkoutPlan? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.status = status
        self.notes = notes
        self.sourcePlan = sourcePlan
    }
}

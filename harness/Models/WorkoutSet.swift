import Foundation
import SwiftData

/// One performed set (reps / weight) for a session exercise.
@Model
final class WorkoutSet {
    @Attribute(.unique) var id: UUID
    var setNumber: Int
    var reps: Int
    var weightKg: Double
    var rpe: Double?
    var userComment: String?
    var loggedAt: Date

    var sessionExercise: SessionExercise?

    init(
        id: UUID = UUID(),
        sessionExercise: SessionExercise? = nil,
        setNumber: Int,
        reps: Int,
        weightKg: Double,
        rpe: Double? = nil,
        userComment: String? = nil,
        loggedAt: Date = .now
    ) {
        self.id = id
        self.sessionExercise = sessionExercise
        self.setNumber = setNumber
        self.reps = reps
        self.weightKg = weightKg
        self.rpe = rpe
        self.userComment = userComment
        self.loggedAt = loggedAt
    }
}

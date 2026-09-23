import Foundation
import SwiftData

@Model
final class WorkoutRoutineExercise {
    @Attribute(.unique) var id: UUID
    var sortOrder: Int
    var plannedName: String
    var createdAt: Date

    var routineDay: WorkoutRoutineDay?
    var exercise: Exercise?

    init(
        id: UUID = UUID(),
        routineDay: WorkoutRoutineDay? = nil,
        exercise: Exercise? = nil,
        sortOrder: Int,
        plannedName: String,
        createdAt: Date = .now
    ) {
        self.id = id
        self.routineDay = routineDay
        self.exercise = exercise
        self.sortOrder = sortOrder
        self.plannedName = plannedName
        self.createdAt = createdAt
    }
}

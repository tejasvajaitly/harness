import Foundation
import SwiftData

@Model
final class WorkoutRoutineDay {
    @Attribute(.unique) var id: UUID
    var title: String
    var sortOrder: Int
    var createdAt: Date
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \WorkoutRoutineExercise.routineDay)
    var exercises: [WorkoutRoutineExercise] = []

    init(
        id: UUID = UUID(),
        title: String,
        sortOrder: Int,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

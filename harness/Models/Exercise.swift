import Foundation
import SwiftData

/// Exercise catalog (bench press, squat, etc.) used across plans and sessions.
@Model
final class Exercise {
    @Attribute(.unique) var id: UUID
    var name: String
    var category: String
    var equipment: String?

    @Relationship(deleteRule: .nullify, inverse: \SessionExercise.exercise)
    var sessionExercises: [SessionExercise] = []

    init(
        id: UUID = UUID(),
        name: String,
        category: String = "strength",
        equipment: String? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.equipment = equipment
    }
}

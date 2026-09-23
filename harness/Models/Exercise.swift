import Foundation
import SwiftData

/// Exercise catalog (bench press, squat, etc.) used across plans and sessions.
@Model
final class Exercise {
    @Attribute(.unique) var id: UUID
    var name: String
    var category: String
    /// Broad movement family, e.g. squat, press, row, curl, hinge.
    var movementPattern: String?
    /// Where this movement is performed, e.g. free weights, cable, selectorized machine, EGYM.
    var equipment: String?
    /// The exact implement, e.g. barbell, dumbbells, rope, EZ-bar, pec deck.
    var implement: String?
    /// Gym-specific equipment brand, e.g. Life Fitness, Matrix, Hammer Strength.
    var equipmentBrand: String?
    /// Gym-specific equipment model or line when visible.
    var equipmentModel: String?
    /// User/gym-specific identifier, e.g. machine number, station label, or EGYM station.
    var equipmentIdentifier: String?
    /// Specific variation name when it matters, e.g. incline, chest-supported, reverse.
    var variation: String?
    /// Bench or machine angle in degrees when the variation depends on angle.
    var benchAngleDegrees: Double?
    /// Cable/machine attachment, e.g. rope, D-handle, straight bar.
    var handleAttachment: String?
    /// Pulley/setup position, e.g. low, high, shoulder height, setting 7.
    var pulleyPosition: String?
    /// How load is selected, e.g. dumbbell pair, barbell total, pin stack, plate loaded.
    var loadingStyle: String?
    /// Smallest normal progression jump for the tracked load, stored in pounds.
    var incrementLb: Double?
    /// Stable setup cues/rules that make this exact exercise repeatable.
    var setupNotes: String?
    /// Progression rule notes beyond the basic increment.
    var progressionNotes: String?
    /// Tracks whether the spec is just a candidate or verified from the user's actual gym.
    var specStatus: String
    /// Where retained setup metadata came from, for example the user or an imported backup.
    var specSource: String?
    /// Last time the gym-specific spec was verified.
    var specVerifiedAt: Date?

    @Relationship(deleteRule: .nullify, inverse: \SessionExercise.exercise)
    var sessionExercises: [SessionExercise] = []

    @Relationship(deleteRule: .nullify, inverse: \WorkoutRoutineExercise.exercise)
    var routineExercises: [WorkoutRoutineExercise] = []

    init(
        id: UUID = UUID(),
        name: String,
        category: String = "strength",
        movementPattern: String? = nil,
        equipment: String? = nil,
        implement: String? = nil,
        equipmentBrand: String? = nil,
        equipmentModel: String? = nil,
        equipmentIdentifier: String? = nil,
        variation: String? = nil,
        benchAngleDegrees: Double? = nil,
        handleAttachment: String? = nil,
        pulleyPosition: String? = nil,
        loadingStyle: String? = nil,
        incrementLb: Double? = nil,
        setupNotes: String? = nil,
        progressionNotes: String? = nil,
        specStatus: String = "candidate",
        specSource: String? = nil,
        specVerifiedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.movementPattern = movementPattern
        self.equipment = equipment
        self.implement = implement
        self.equipmentBrand = equipmentBrand
        self.equipmentModel = equipmentModel
        self.equipmentIdentifier = equipmentIdentifier
        self.variation = variation
        self.benchAngleDegrees = benchAngleDegrees
        self.handleAttachment = handleAttachment
        self.pulleyPosition = pulleyPosition
        self.loadingStyle = loadingStyle
        self.incrementLb = incrementLb
        self.setupNotes = setupNotes
        self.progressionNotes = progressionNotes
        self.specStatus = specStatus
        self.specSource = specSource
        self.specVerifiedAt = specVerifiedAt
    }
}

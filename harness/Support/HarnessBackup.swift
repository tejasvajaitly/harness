import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct HarnessBackup: Codable {
    static let currentVersion = 2

    let formatVersion: Int
    let createdAt: Date
    let exercises: [ExerciseRecord]
    let onboardingStates: [OnboardingRecord]
    let routineDays: [RoutineDayRecord]
    let routineExercises: [RoutineExerciseRecord]
    let sessions: [SessionRecord]
    let sessionExercises: [SessionExerciseRecord]
    let sets: [SetRecord]

    var workoutCount: Int { sessions.count }

    @MainActor
    static func make(from context: ModelContext) throws -> Self {
        let backup = Self(
            formatVersion: currentVersion,
            createdAt: .now,
            exercises: try context.fetch(FetchDescriptor<Exercise>()).map(ExerciseRecord.init),
            onboardingStates: try context.fetch(FetchDescriptor<OnboardingState>()).map(OnboardingRecord.init),
            routineDays: try context.fetch(FetchDescriptor<WorkoutRoutineDay>()).map(RoutineDayRecord.init),
            routineExercises: try context.fetch(FetchDescriptor<WorkoutRoutineExercise>()).map(RoutineExerciseRecord.init),
            sessions: try context.fetch(FetchDescriptor<WorkoutSession>()).map(SessionRecord.init),
            sessionExercises: try context.fetch(FetchDescriptor<SessionExercise>()).map(SessionExerciseRecord.init),
            sets: try context.fetch(FetchDescriptor<WorkoutSet>()).map(SetRecord.init)
        )
        try backup.validate()
        return backup
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(Self.self, from: data)
        try backup.validate()
        return backup
    }

    @MainActor
    func restore(in context: ModelContext) throws {
        try validate()
        do {
            try deleteCurrentData(in: context)

            let exerciseByID = Dictionary(uniqueKeysWithValues: exercises.map { record in
                let model = record.model
                context.insert(model)
                return (record.id, model)
            })
            onboardingStates.forEach { context.insert($0.model) }

            let dayByID = Dictionary(uniqueKeysWithValues: routineDays.map { record in
                let model = record.model
                context.insert(model)
                return (record.id, model)
            })
            routineExercises.forEach {
                context.insert($0.model(
                    day: $0.routineDayID.flatMap { dayByID[$0] },
                    exercise: $0.exerciseID.flatMap { exerciseByID[$0] }
                ))
            }

            let sessionByID = Dictionary(uniqueKeysWithValues: sessions.map { record in
                let model = record.model
                context.insert(model)
                return (record.id, model)
            })
            let sessionExerciseByID = Dictionary(uniqueKeysWithValues: sessionExercises.map { record in
                let model = record.model(
                    session: record.sessionID.flatMap { sessionByID[$0] },
                    exercise: record.exerciseID.flatMap { exerciseByID[$0] }
                )
                context.insert(model)
                return (record.id, model)
            })
            sets.forEach {
                context.insert($0.model(sessionExercise: $0.sessionExerciseID.flatMap { sessionExerciseByID[$0] }))
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func validate() throws {
        guard formatVersion == Self.currentVersion else { throw BackupError.unsupportedVersion(formatVersion) }
        try requireUnique(exercises.map(\.id), name: "exercise")
        try requireUnique(onboardingStates.map(\.id), name: "onboarding state")
        try requireUnique(routineDays.map(\.id), name: "routine day")
        try requireUnique(routineExercises.map(\.id), name: "routine exercise")
        try requireUnique(sessions.map(\.id), name: "session")
        try requireUnique(sessionExercises.map(\.id), name: "session exercise")
        try requireUnique(sets.map(\.id), name: "set")

        let exerciseIDs = Set(exercises.map(\.id))
        let dayIDs = Set(routineDays.map(\.id))
        let sessionIDs = Set(sessions.map(\.id))
        let sessionExerciseIDs = Set(sessionExercises.map(\.id))
        guard routineExercises.allSatisfy({
            requiredReference($0.routineDayID, in: dayIDs) && optionalReference($0.exerciseID, in: exerciseIDs)
        }), sessionExercises.allSatisfy({
            requiredReference($0.sessionID, in: sessionIDs) && optionalReference($0.exerciseID, in: exerciseIDs)
        }), sets.allSatisfy({ requiredReference($0.sessionExerciseID, in: sessionExerciseIDs) }) else {
            throw BackupError.brokenRelationship
        }
    }

    private func optionalReference(_ id: UUID?, in ids: Set<UUID>) -> Bool { id.map(ids.contains) ?? true }
    private func requiredReference(_ id: UUID?, in ids: Set<UUID>) -> Bool { id.map(ids.contains) ?? false }

    private func requireUnique<T: Hashable>(_ values: [T], name: String) throws {
        guard Set(values).count == values.count else { throw BackupError.duplicateIdentifier(name) }
    }

    @MainActor
    private func deleteCurrentData(in context: ModelContext) throws {
        for record in try context.fetch(FetchDescriptor<WorkoutSet>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<SessionExercise>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<WorkoutSession>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<WorkoutRoutineExercise>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<WorkoutRoutineDay>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<Exercise>()) { context.delete(record) }
        for record in try context.fetch(FetchDescriptor<OnboardingState>()) { context.delete(record) }
    }
}

extension HarnessBackup {
    struct ExerciseRecord: Codable {
        let id: UUID
        let name: String
        let category: String
        let movementPattern: String?
        let equipment: String?
        let implement: String?
        let equipmentBrand: String?
        let equipmentModel: String?
        let equipmentIdentifier: String?
        let variation: String?
        let benchAngleDegrees: Double?
        let handleAttachment: String?
        let pulleyPosition: String?
        let loadingStyle: String?
        let incrementLb: Double?
        let setupNotes: String?
        let progressionNotes: String?
        let specStatus: String
        let specSource: String?
        let specVerifiedAt: Date?

        init(_ value: Exercise) {
            id = value.id; name = value.name; category = value.category
            movementPattern = value.movementPattern; equipment = value.equipment; implement = value.implement
            equipmentBrand = value.equipmentBrand; equipmentModel = value.equipmentModel
            equipmentIdentifier = value.equipmentIdentifier; variation = value.variation
            benchAngleDegrees = value.benchAngleDegrees; handleAttachment = value.handleAttachment
            pulleyPosition = value.pulleyPosition; loadingStyle = value.loadingStyle
            incrementLb = value.incrementLb; setupNotes = value.setupNotes
            progressionNotes = value.progressionNotes; specStatus = value.specStatus
            specSource = value.specSource; specVerifiedAt = value.specVerifiedAt
        }

        var model: Exercise {
            Exercise(
                id: id, name: name, category: category, movementPattern: movementPattern,
                equipment: equipment, implement: implement, equipmentBrand: equipmentBrand,
                equipmentModel: equipmentModel, equipmentIdentifier: equipmentIdentifier,
                variation: variation, benchAngleDegrees: benchAngleDegrees,
                handleAttachment: handleAttachment, pulleyPosition: pulleyPosition,
                loadingStyle: loadingStyle, incrementLb: incrementLb, setupNotes: setupNotes,
                progressionNotes: progressionNotes, specStatus: specStatus,
                specSource: specSource, specVerifiedAt: specVerifiedAt
            )
        }
    }

    struct OnboardingRecord: Codable {
        let id: UUID
        let isCompleted: Bool
        let completedAt: Date?
        let updatedAt: Date

        init(_ value: OnboardingState) {
            id = value.id; isCompleted = value.isCompleted
            completedAt = value.completedAt; updatedAt = value.updatedAt
        }

        var model: OnboardingState {
            OnboardingState(id: id, isCompleted: isCompleted, completedAt: completedAt, updatedAt: updatedAt)
        }
    }

    struct RoutineDayRecord: Codable {
        let id: UUID
        let title: String
        let sortOrder: Int
        let createdAt: Date
        let updatedAt: Date

        init(_ value: WorkoutRoutineDay) {
            id = value.id; title = value.title; sortOrder = value.sortOrder
            createdAt = value.createdAt; updatedAt = value.updatedAt
        }

        var model: WorkoutRoutineDay {
            WorkoutRoutineDay(id: id, title: title, sortOrder: sortOrder, createdAt: createdAt, updatedAt: updatedAt)
        }
    }

    struct RoutineExerciseRecord: Codable {
        let id: UUID
        let routineDayID: UUID?
        let exerciseID: UUID?
        let sortOrder: Int
        let plannedName: String
        let createdAt: Date

        init(_ value: WorkoutRoutineExercise) {
            id = value.id; routineDayID = value.routineDay?.id; exerciseID = value.exercise?.id
            sortOrder = value.sortOrder; plannedName = value.plannedName; createdAt = value.createdAt
        }

        func model(day: WorkoutRoutineDay?, exercise: Exercise?) -> WorkoutRoutineExercise {
            WorkoutRoutineExercise(
                id: id, routineDay: day, exercise: exercise,
                sortOrder: sortOrder, plannedName: plannedName, createdAt: createdAt
            )
        }
    }

    struct SessionRecord: Codable {
        let id: UUID
        let startedAt: Date
        let endedAt: Date?
        let status: String
        let title: String?
        let chatMessagesData: Data?
        let chatUIMessagesData: Data?

        init(_ value: WorkoutSession) {
            id = value.id; startedAt = value.startedAt; endedAt = value.endedAt
            status = value.status; title = value.title
            chatMessagesData = value.chatMessagesData; chatUIMessagesData = value.chatUIMessagesData
        }

        var model: WorkoutSession {
            WorkoutSession(
                id: id, startedAt: startedAt, endedAt: endedAt, status: status,
                title: title, chatMessagesData: chatMessagesData, chatUIMessagesData: chatUIMessagesData
            )
        }
    }

    struct SessionExerciseRecord: Codable {
        let id: UUID
        let sessionID: UUID?
        let exerciseID: UUID?
        let sortOrder: Int
        let startedAt: Date?
        let completedAt: Date?

        init(_ value: SessionExercise) {
            id = value.id; sessionID = value.session?.id; exerciseID = value.exercise?.id
            sortOrder = value.sortOrder; startedAt = value.startedAt; completedAt = value.completedAt
        }

        func model(session: WorkoutSession?, exercise: Exercise?) -> SessionExercise {
            SessionExercise(
                id: id, session: session, exercise: exercise, sortOrder: sortOrder,
                startedAt: startedAt, completedAt: completedAt
            )
        }
    }

    struct SetRecord: Codable {
        let id: UUID
        let sessionExerciseID: UUID?
        let setNumber: Int
        let reps: Int
        let weightLb: Double
        let rpe: Double?
        let userComment: String?
        let loggedAt: Date

        init(_ value: WorkoutSet) {
            id = value.id; sessionExerciseID = value.sessionExercise?.id
            setNumber = value.setNumber; reps = value.reps; weightLb = value.weightLb
            rpe = value.rpe; userComment = value.userComment; loggedAt = value.loggedAt
        }

        func model(sessionExercise: SessionExercise?) -> WorkoutSet {
            WorkoutSet(
                id: id, sessionExercise: sessionExercise, setNumber: setNumber,
                reps: reps, weightLb: weightLb, rpe: rpe,
                userComment: userComment, loggedAt: loggedAt
            )
        }
    }

    enum BackupError: LocalizedError {
        case unsupportedVersion(Int)
        case duplicateIdentifier(String)
        case brokenRelationship

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let version): "This backup uses unsupported format version \(version)."
            case .duplicateIdentifier(let name): "This backup contains a duplicate \(name)."
            case .brokenRelationship: "This backup is incomplete or has broken record relationships."
            }
        }
    }
}

struct HarnessBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

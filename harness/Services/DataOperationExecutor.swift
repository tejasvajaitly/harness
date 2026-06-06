import Foundation
import SwiftData

@ModelActor
actor DataOperationExecutor {
    func perform(
        entity rawEntity: String,
        operation rawOperation: String,
        id rawID: String?,
        dataJSON: String?
    ) -> String {
        do {
            let result = try execute(
                entity: rawEntity,
                operation: rawOperation,
                id: rawID,
                dataJSON: dataJSON
            )
            return result.encoded()
        } catch let error as DataOperationValidationError {
            return DataOperationResult.failure(error.errorDescription ?? "Invalid data operation.").encoded()
        } catch {
            return DataOperationResult.failure(String(describing: error)).encoded()
        }
    }

    private func execute(
        entity rawEntity: String,
        operation rawOperation: String,
        id rawID: String?,
        dataJSON: String?
    ) throws -> DataOperationResult {
        guard let entity = DataEntityKind.resolve(rawEntity) else {
            throw DataOperationValidationError.invalidEntity(rawEntity)
        }
        guard let operation = DataOperationKind.resolve(rawOperation) else {
            throw DataOperationValidationError.invalidOperation(rawOperation)
        }

        let payload = try DataPayloadParser.parseObject(dataJSON)
        let id = try parseOptionalID(rawID)

        switch operation {
        case .create:
            guard id == nil else { throw DataOperationValidationError.unexpectedID(operation: "create") }
            guard !payload.isEmpty else { throw DataOperationValidationError.missingData(operation: "create") }
            return try create(entity: entity, payload: payload)
        case .read:
            return try read(entity: entity, id: id, payload: payload)
        case .update:
            guard let id else { throw DataOperationValidationError.missingID(operation: "update") }
            guard !payload.isEmpty else { throw DataOperationValidationError.missingData(operation: "update") }
            return try update(entity: entity, id: id, payload: payload)
        case .delete:
            guard let id else { throw DataOperationValidationError.missingID(operation: "delete") }
            return try delete(entity: entity, id: id)
        }
    }

    private func parseOptionalID(_ raw: String?) throws -> UUID? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        guard let uuid = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw DataOperationValidationError.invalidData("id must be a valid UUID string.")
        }
        return uuid
    }

    private func parseRequiredUUID(_ payload: [String: HarnessJSONValue], keys: [String]) throws -> UUID {
        for key in keys {
            if let value = payload[key]?.stringValue, let uuid = UUID(uuidString: value) {
                return uuid
            }
        }
        throw DataOperationValidationError.invalidData("Missing required UUID field: \(keys.joined(separator: " or ")).")
    }

    private func save() throws {
        if modelContext.hasChanges {
            try modelContext.save()
        }
    }

    // MARK: - Create

    private func create(entity: DataEntityKind, payload: [String: HarnessJSONValue]) throws -> DataOperationResult {
        switch entity {
        case .exercise:
            guard let name = payload["name"]?.stringValue, !name.isEmpty else {
                throw DataOperationValidationError.invalidData("exercise create requires data.name.")
            }
            let record = Exercise(
                name: name,
                category: payload["category"]?.stringValue ?? "strength",
                equipment: payload["equipment"]?.stringValue
            )
            modelContext.insert(record)
            try save()
            return .success(entity: entity.rawValue, operation: "create", id: record.id.uuidString, records: [exerciseRecord(record)])

        case .workoutPlan:
            guard let name = payload["name"]?.stringValue, !name.isEmpty else {
                throw DataOperationValidationError.invalidData("workoutPlan create requires data.name.")
            }
            let record = WorkoutPlan(
                name: name,
                notes: payload["notes"]?.stringValue,
                createdAt: parseDate(payload["createdAt"]) ?? .now
            )
            modelContext.insert(record)
            try save()
            return .success(entity: entity.rawValue, operation: "create", id: record.id.uuidString, records: [workoutPlanRecord(record)])

        case .workoutSession:
            var sourcePlan: WorkoutPlan?
            if let planID = payload["workoutPlanId"]?.stringValue.flatMap(UUID.init(uuidString:))
                ?? payload["planId"]?.stringValue.flatMap(UUID.init(uuidString:)) {
                guard let plan = fetchWorkoutPlan(id: planID) else {
                    throw DataOperationValidationError.notFound(entity: "workoutPlan", id: planID.uuidString)
                }
                sourcePlan = plan
            }
            let record = WorkoutSession(
                startedAt: parseDate(payload["startedAt"]) ?? .now,
                status: payload["status"]?.stringValue ?? "inProgress",
                notes: payload["notes"]?.stringValue,
                sourcePlan: sourcePlan
            )
            modelContext.insert(record)
            if let plan = sourcePlan {
                try copyPlanExercises(from: plan, into: record)
            }
            try save()
            return .success(entity: entity.rawValue, operation: "create", id: record.id.uuidString, records: [workoutSessionRecord(record)])

        case .sessionExercise:
            let exerciseID = try parseRequiredUUID(payload, keys: ["exerciseId"])
            guard let exercise = fetchExercise(id: exerciseID) else {
                throw DataOperationValidationError.notFound(entity: "exercise", id: exerciseID.uuidString)
            }

            let planID = payload["workoutPlanId"]?.stringValue.flatMap(UUID.init(uuidString:))
                ?? payload["planId"]?.stringValue.flatMap(UUID.init(uuidString:))
            let sessionID = payload["workoutSessionId"]?.stringValue.flatMap(UUID.init(uuidString:))
                ?? payload["sessionId"]?.stringValue.flatMap(UUID.init(uuidString:))

            let record: SessionExercise
            if let planID {
                guard let plan = fetchWorkoutPlan(id: planID) else {
                    throw DataOperationValidationError.notFound(entity: "workoutPlan", id: planID.uuidString)
                }
                record = SessionExercise(
                    plan: plan,
                    exercise: exercise,
                    targetSets: payload["targetSets"]?.intValue,
                    targetRepRange: payload["targetRepRange"]?.stringValue,
                    sortOrder: payload["sortOrder"]?.intValue ?? plan.sessionExercises.count
                )
            } else if let sessionID {
                guard let session = fetchWorkoutSession(id: sessionID) else {
                    throw DataOperationValidationError.notFound(entity: "workoutSession", id: sessionID.uuidString)
                }
                record = SessionExercise(
                    session: session,
                    exercise: exercise,
                    targetSets: payload["targetSets"]?.intValue,
                    targetRepRange: payload["targetRepRange"]?.stringValue,
                    sortOrder: payload["sortOrder"]?.intValue ?? session.sessionExercises.count
                )
            } else {
                throw DataOperationValidationError.invalidData(
                    "sessionExercise create requires data.workoutPlanId or data.workoutSessionId."
                )
            }
            modelContext.insert(record)
            try save()
            return .success(entity: entity.rawValue, operation: "create", id: record.id.uuidString, records: [sessionExerciseRecord(record)])

        case .set:
            let exerciseID = try parseRequiredUUID(
                payload,
                keys: ["sessionExerciseId", "exerciseBlockId", "blockId"]
            )
            guard let sessionExercise = fetchSessionExercise(id: exerciseID) else {
                throw DataOperationValidationError.notFound(entity: "sessionExercise", id: exerciseID.uuidString)
            }
            guard let reps = payload["reps"]?.intValue else {
                throw DataOperationValidationError.invalidData("set create requires data.reps.")
            }
            let weight = payload["weightKg"]?.doubleValue ?? payload["weight"]?.doubleValue
            guard let weightKg = weight else {
                throw DataOperationValidationError.invalidData("set create requires data.weightKg (or weight).")
            }
            let record = WorkoutSet(
                sessionExercise: sessionExercise,
                setNumber: payload["setNumber"]?.intValue ?? (sessionExercise.sets.count + 1),
                reps: reps,
                weightKg: weightKg,
                rpe: payload["rpe"]?.doubleValue,
                userComment: payload["userComment"]?.stringValue,
                loggedAt: parseDate(payload["loggedAt"]) ?? .now
            )
            modelContext.insert(record)
            try save()
            return .success(entity: entity.rawValue, operation: "create", id: record.id.uuidString, records: [setRecord(record)])
        }
    }

    // MARK: - Read

    private func read(entity: DataEntityKind, id: UUID?, payload: [String: HarnessJSONValue]) throws -> DataOperationResult {
        if let id {
            guard let record = try fetchSingle(entity: entity, id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            return .success(entity: entity.rawValue, operation: "read", id: id.uuidString, records: [record])
        }

        let records: [[String: HarnessJSONValue]]
        switch entity {
        case .exercise:
            var descriptor = FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)])
            if let filter = payload["nameContains"]?.stringValue, !filter.isEmpty {
                descriptor.predicate = #Predicate { $0.name.localizedStandardContains(filter) }
            }
            records = try modelContext.fetch(descriptor).map(exerciseRecord)
        case .workoutPlan:
            var descriptor = FetchDescriptor<WorkoutPlan>(sortBy: [SortDescriptor(\.name)])
            if let filter = payload["nameContains"]?.stringValue, !filter.isEmpty {
                descriptor.predicate = #Predicate { $0.name.localizedStandardContains(filter) }
            }
            records = try modelContext.fetch(descriptor).map(workoutPlanRecord)
        case .workoutSession:
            var descriptor = FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
            if let status = payload["status"]?.stringValue {
                descriptor.predicate = #Predicate { $0.status == status }
            }
            records = try modelContext.fetch(descriptor).map(workoutSessionRecord)
        case .sessionExercise:
            var descriptor = FetchDescriptor<SessionExercise>(sortBy: [SortDescriptor(\.sortOrder)])
            if let planID = payload["workoutPlanId"]?.stringValue ?? payload["planId"]?.stringValue,
               let uuid = UUID(uuidString: planID) {
                descriptor.predicate = #Predicate { $0.plan?.id == uuid }
            } else if let sessionID = payload["workoutSessionId"]?.stringValue ?? payload["sessionId"]?.stringValue,
                      let uuid = UUID(uuidString: sessionID) {
                descriptor.predicate = #Predicate { $0.session?.id == uuid }
            }
            records = try modelContext.fetch(descriptor).map(sessionExerciseRecord)
        case .set:
            var descriptor = FetchDescriptor<WorkoutSet>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)])
            if let seID = payload["sessionExerciseId"]?.stringValue
                ?? payload["exerciseBlockId"]?.stringValue
                ?? payload["blockId"]?.stringValue,
               let uuid = UUID(uuidString: seID) {
                descriptor.predicate = #Predicate { $0.sessionExercise?.id == uuid }
            }
            records = try modelContext.fetch(descriptor).prefix(100).map(setRecord)
        }

        return .success(entity: entity.rawValue, operation: "read", records: records)
    }

    private func fetchSingle(entity: DataEntityKind, id: UUID) throws -> [String: HarnessJSONValue]? {
        switch entity {
        case .exercise:
            return fetchExercise(id: id).map(exerciseRecord)
        case .workoutPlan:
            return fetchWorkoutPlan(id: id).map(workoutPlanRecord)
        case .workoutSession:
            return fetchWorkoutSession(id: id).map(workoutSessionRecord)
        case .sessionExercise:
            return fetchSessionExercise(id: id).map(sessionExerciseRecord)
        case .set:
            return fetchSet(id: id).map(setRecord)
        }
    }

    // MARK: - Update

    private func update(entity: DataEntityKind, id: UUID, payload: [String: HarnessJSONValue]) throws -> DataOperationResult {
        switch entity {
        case .exercise:
            guard let record = fetchExercise(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            if let name = payload["name"]?.stringValue { record.name = name }
            if let category = payload["category"]?.stringValue { record.category = category }
            if payload.keys.contains("equipment") { record.equipment = payload["equipment"]?.stringValue }
            try save()
            return .success(entity: entity.rawValue, operation: "update", id: id.uuidString, records: [exerciseRecord(record)])

        case .workoutPlan:
            guard let record = fetchWorkoutPlan(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            if let name = payload["name"]?.stringValue { record.name = name }
            if payload.keys.contains("notes") { record.notes = payload["notes"]?.stringValue }
            try save()
            return .success(entity: entity.rawValue, operation: "update", id: id.uuidString, records: [workoutPlanRecord(record)])

        case .workoutSession:
            guard let record = fetchWorkoutSession(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            if let startedAt = parseDate(payload["startedAt"]) { record.startedAt = startedAt }
            if let status = payload["status"]?.stringValue { record.status = status }
            if payload.keys.contains("notes") { record.notes = payload["notes"]?.stringValue }
            try save()
            return .success(entity: entity.rawValue, operation: "update", id: id.uuidString, records: [workoutSessionRecord(record)])

        case .sessionExercise:
            guard let record = fetchSessionExercise(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            if let planID = payload["workoutPlanId"]?.stringValue.flatMap(UUID.init(uuidString:)),
               let plan = fetchWorkoutPlan(id: planID) {
                record.plan = plan
                record.session = nil
            }
            if let sessionID = payload["workoutSessionId"]?.stringValue.flatMap(UUID.init(uuidString:)),
               let session = fetchWorkoutSession(id: sessionID) {
                record.session = session
                record.plan = nil
            }
            if let exerciseID = payload["exerciseId"]?.stringValue.flatMap(UUID.init(uuidString:)),
               let exercise = fetchExercise(id: exerciseID) {
                record.exercise = exercise
            }
            if let targetSets = payload["targetSets"]?.intValue { record.targetSets = targetSets }
            if let targetRepRange = payload["targetRepRange"]?.stringValue { record.targetRepRange = targetRepRange }
            if let sortOrder = payload["sortOrder"]?.intValue { record.sortOrder = sortOrder }
            try save()
            return .success(entity: entity.rawValue, operation: "update", id: id.uuidString, records: [sessionExerciseRecord(record)])

        case .set:
            guard let record = fetchSet(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            if let seID = payload["sessionExerciseId"]?.stringValue.flatMap(UUID.init(uuidString:))
                ?? payload["exerciseBlockId"]?.stringValue.flatMap(UUID.init(uuidString:)),
               let se = fetchSessionExercise(id: seID) {
                record.sessionExercise = se
            }
            if let setNumber = payload["setNumber"]?.intValue { record.setNumber = setNumber }
            if let reps = payload["reps"]?.intValue { record.reps = reps }
            if let weight = payload["weightKg"]?.doubleValue ?? payload["weight"]?.doubleValue { record.weightKg = weight }
            if payload.keys.contains("rpe") { record.rpe = payload["rpe"]?.doubleValue }
            if payload.keys.contains("userComment") { record.userComment = payload["userComment"]?.stringValue }
            if let loggedAt = parseDate(payload["loggedAt"]) { record.loggedAt = loggedAt }
            try save()
            return .success(entity: entity.rawValue, operation: "update", id: id.uuidString, records: [setRecord(record)])
        }
    }

    // MARK: - Delete

    private func delete(entity: DataEntityKind, id: UUID) throws -> DataOperationResult {
        switch entity {
        case .exercise:
            guard let record = fetchExercise(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            modelContext.delete(record)
        case .workoutPlan:
            guard let record = fetchWorkoutPlan(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            modelContext.delete(record)
        case .workoutSession:
            guard let record = fetchWorkoutSession(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            modelContext.delete(record)
        case .sessionExercise:
            guard let record = fetchSessionExercise(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            modelContext.delete(record)
        case .set:
            guard let record = fetchSet(id: id) else {
                throw DataOperationValidationError.notFound(entity: entity.rawValue, id: id.uuidString)
            }
            modelContext.delete(record)
        }
        try save()
        return .success(entity: entity.rawValue, operation: "delete", id: id.uuidString)
    }

    // MARK: - Fetch helpers

    private func fetchExercise(id: UUID) -> Exercise? {
        let descriptor = FetchDescriptor<Exercise>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchWorkoutPlan(id: UUID) -> WorkoutPlan? {
        let descriptor = FetchDescriptor<WorkoutPlan>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchWorkoutSession(id: UUID) -> WorkoutSession? {
        let descriptor = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchSessionExercise(id: UUID) -> SessionExercise? {
        let descriptor = FetchDescriptor<SessionExercise>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    private func fetchSet(id: UUID) -> WorkoutSet? {
        let descriptor = FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.id == id })
        return try? modelContext.fetch(descriptor).first
    }

    private func copyPlanExercises(from plan: WorkoutPlan, into session: WorkoutSession) throws {
        let sorted = plan.sessionExercises.sorted { $0.sortOrder < $1.sortOrder }
        for item in sorted {
            guard let exercise = item.exercise else { continue }
            let copy = SessionExercise(
                session: session,
                exercise: exercise,
                targetSets: item.targetSets,
                targetRepRange: item.targetRepRange,
                sortOrder: item.sortOrder
            )
            modelContext.insert(copy)
        }
    }

    // MARK: - Serialization

    private func parseDate(_ value: HarnessJSONValue?) -> Date? {
        guard let string = value?.stringValue else { return nil }
        return ISO8601DateFormatter().date(from: string)
    }

    private func exerciseRecord(_ record: Exercise) -> [String: HarnessJSONValue] {
        [
            "id": .string(record.id.uuidString),
            "name": .string(record.name),
            "category": .string(record.category),
            "equipment": record.equipment.map(HarnessJSONValue.string) ?? .null,
        ]
    }

    private func workoutPlanRecord(_ record: WorkoutPlan) -> [String: HarnessJSONValue] {
        [
            "id": .string(record.id.uuidString),
            "name": .string(record.name),
            "notes": record.notes.map(HarnessJSONValue.string) ?? .null,
            "createdAt": .string(ISO8601DateFormatter().string(from: record.createdAt)),
            "sessionExerciseCount": .int(record.sessionExercises.count),
        ]
    }

    private func workoutSessionRecord(_ record: WorkoutSession) -> [String: HarnessJSONValue] {
        [
            "id": .string(record.id.uuidString),
            "startedAt": .string(ISO8601DateFormatter().string(from: record.startedAt)),
            "status": .string(record.status),
            "notes": record.notes.map(HarnessJSONValue.string) ?? .null,
            "workoutPlanId": record.sourcePlan.map { .string($0.id.uuidString) } ?? .null,
            "workoutPlanName": record.sourcePlan.map { .string($0.name) } ?? .null,
            "sessionExerciseCount": .int(record.sessionExercises.count),
        ]
    }

    private func sessionExerciseRecord(_ record: SessionExercise) -> [String: HarnessJSONValue] {
        [
            "id": .string(record.id.uuidString),
            "workoutPlanId": .string(record.plan?.id.uuidString ?? ""),
            "workoutSessionId": .string(record.session?.id.uuidString ?? ""),
            "exerciseId": .string(record.exercise?.id.uuidString ?? ""),
            "exerciseName": .string(record.exercise?.name ?? ""),
            "targetSets": record.targetSets.map { .int($0) } ?? .null,
            "targetRepRange": record.targetRepRange.map(HarnessJSONValue.string) ?? .null,
            "sortOrder": .int(record.sortOrder),
            "setCount": .int(record.sets.count),
        ]
    }

    private func setRecord(_ record: WorkoutSet) -> [String: HarnessJSONValue] {
        [
            "id": .string(record.id.uuidString),
            "sessionExerciseId": .string(record.sessionExercise?.id.uuidString ?? ""),
            "setNumber": .int(record.setNumber),
            "reps": .int(record.reps),
            "weightKg": .double(record.weightKg),
            "rpe": record.rpe.map { .double($0) } ?? .null,
            "userComment": record.userComment.map(HarnessJSONValue.string) ?? .null,
            "loggedAt": .string(ISO8601DateFormatter().string(from: record.loggedAt)),
        ]
    }
}

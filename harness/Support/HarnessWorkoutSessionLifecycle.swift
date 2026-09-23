import Foundation
import SwiftData

enum HarnessWorkoutSessionLifecycle {
    @MainActor
    static func startSession(plan: WorkoutSessionPlan, in context: ModelContext) throws -> WorkoutSession {
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "inProgress" }
        )
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            return existing
        }

        let record = WorkoutSession(
            startedAt: .now,
            status: "inProgress",
            title: plan.title
        )
        context.insert(record)
        let catalog = try context.fetch(FetchDescriptor<Exercise>())
        for (index, planned) in plan.exercises.enumerated() {
            guard let exercise = catalog.first(where: {
                $0.id == planned.exerciseId
                    || $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        .caseInsensitiveCompare(planned.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
            }) else { continue }
            let sessionExercise = SessionExercise(
                session: record,
                exercise: exercise,
                sortOrder: index
            )
            context.insert(sessionExercise)
            record.sessionExercises.append(sessionExercise)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return record
    }

    @MainActor
    static func endSession(_ session: WorkoutSession, in context: ModelContext) throws {
        let now = Date.now
        session.status = "completed"
        if session.endedAt == nil {
            session.endedAt = now
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    @MainActor
    static func resumeSession(_ session: WorkoutSession, in context: ModelContext) throws -> Bool {
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "inProgress" }
        )
        descriptor.fetchLimit = 1
        guard try context.fetch(descriptor).first == nil else { return false }

        if let endedAt = session.endedAt {
            session.startedAt = session.startedAt.addingTimeInterval(Date.now.timeIntervalSince(endedAt))
        }
        session.endedAt = nil
        session.status = "inProgress"
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return true
    }
}

enum HarnessWorkoutElapsedTime {
    static func format(since startedAt: Date, now: Date = .now) -> String {
        let total = max(0, Int(now.timeIntervalSince(startedAt)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

import Foundation
import SwiftData

// MARK: - Types

enum WorkoutSessionFocus: String, CaseIterable, Hashable, Sendable {
    case push
    case pull
    case legs
    case fullBody
    case upper
    case lower

    var displayTitle: String {
        switch self {
        case .push: return "Push Day"
        case .pull: return "Pull Day"
        case .legs: return "Legs Day"
        case .fullBody: return "Full Body"
        case .upper: return "Upper Body"
        case .lower: return "Lower Body"
        }
    }

    static func from(title: String?) -> WorkoutSessionFocus? {
        guard let title else { return nil }
        let normalized = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if normalized.isEmpty { return nil }

        if normalized.contains("push") { return .push }
        if normalized.contains("pull") { return .pull }
        if normalized.contains("leg") { return .legs }
        if normalized.contains("full") { return .fullBody }
        if normalized.contains("upper") { return .upper }
        if normalized.contains("lower") { return .lower }
        return nil
    }
}

struct WorkoutSetTarget: Equatable, Sendable {
    let reps: Int
    let weightLb: Double
}

struct WorkoutRepRange: Equatable, Sendable {
    let lowerBound: Int
    let upperBound: Int
    let setCount: Int

    var displayText: String {
        "\(setCount) sets, \(lowerBound)-\(upperBound) reps"
    }

    static func defaultRange(for exerciseName: String) -> WorkoutRepRange {
        let normalized = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let loadedMovementKeywords = [
            "leg extension", "leg curl", "chest press", "shoulder press",
            "lat pulldown", "row", "pull-up", "pull up", "pullup",
        ]

        if loadedMovementKeywords.contains(where: { normalized.contains($0) }) {
            return WorkoutRepRange(lowerBound: 5, upperBound: 8, setCount: 3)
        }

        return WorkoutRepRange(lowerBound: 5, upperBound: 10, setCount: 3)
    }
}

struct WorkoutExercisePlan: Equatable, Sendable {
    let exerciseId: UUID
    let exerciseName: String
    let sets: [WorkoutSetTarget]
    let repRange: WorkoutRepRange

    init(
        exerciseId: UUID,
        exerciseName: String,
        sets: [WorkoutSetTarget],
        repRange: WorkoutRepRange? = nil
    ) {
        self.exerciseId = exerciseId
        self.exerciseName = exerciseName
        self.sets = sets
        self.repRange = repRange ?? WorkoutRepRange.defaultRange(for: exerciseName)
    }
}

struct WorkoutSessionPlan: Equatable, Sendable {
    let focus: WorkoutSessionFocus?
    let title: String
    let rationale: String
    let exercises: [WorkoutExercisePlan]
    let basedOnSessionId: UUID?
    let basedOnSessionDate: Date?
    let isColdStart: Bool
}

// MARK: - Engine

enum WorkoutSessionEngine {
    private static let historyLimit = 50

    @MainActor
    static func planNextSession(modelContainer: ModelContainer) -> WorkoutSessionPlan {
        let context = ModelContext(modelContainer)
        let completed = fetchCompletedSessions(context: context)
        let routineDays = fetchRoutineDays(context: context)

        if !routineDays.isEmpty {
            return routineNextSessionPlan(routineDays: routineDays, completedSessions: completed)
        }

        let isColdStart = completed.isEmpty

        if isColdStart {
            return WorkoutSessionPlan(
                focus: nil,
                title: "Workout",
                rationale: "First workout — no history yet.",
                exercises: [],
                basedOnSessionId: nil,
                basedOnSessionDate: nil,
                isColdStart: true
            )
        }

        let recentSessions = Array(completed.prefix(5))
        let lastSession = completed.first
        let lastFocus = lastSession.flatMap { classify(session: $0) }
        let nextFocus = inferNextFocus(from: recentSessions)
        let referenceSession = completed.first { classify(session: $0) == nextFocus }
        let exercises = referenceSession.map { exercisePlans(from: $0) } ?? []

        let rationale = buildRationale(
            nextFocus: nextFocus,
            lastSession: lastSession,
            lastFocus: lastFocus,
            referenceSession: referenceSession
        )

        return WorkoutSessionPlan(
            focus: nextFocus,
            title: nextFocus.displayTitle,
            rationale: rationale,
            exercises: exercises,
            basedOnSessionId: referenceSession?.id,
            basedOnSessionDate: referenceSession?.startedAt,
            isColdStart: false
        )
    }

    @MainActor
    static func planDuringActiveSession(_ session: WorkoutSession, modelContainer: ModelContainer) -> WorkoutSessionPlan {
        let context = ModelContext(modelContainer)
        let completed = fetchCompletedSessions(context: context)
        let routineDays = fetchRoutineDays(context: context)

        if !routineDays.isEmpty {
            if let routineDay = routineDays.first(where: {
                titleMatches($0.title, session.displayTitle)
            }) {
                let referenceSession = completed.first {
                    titleMatches($0.displayTitle, routineDay.title)
                }
                let title = routineDisplayTitle(routineDay.title)

                return WorkoutSessionPlan(
                    focus: WorkoutSessionFocus.from(title: title),
                    title: title,
                    rationale: referenceSession.map {
                        "Routine from onboarding. Targets from last \(title) on \(formatDate($0.startedAt))."
                    } ?? "Routine from onboarding. First pass through \(title).",
                    exercises: routineExercisePlans(from: routineDay, referenceSession: referenceSession),
                    basedOnSessionId: referenceSession?.id,
                    basedOnSessionDate: referenceSession?.startedAt,
                    isColdStart: false
                )
            }
        }

        let inProgressExercises = session.sessionExercises.sorted { lhs, rhs in
            if lhs.sortOrder == rhs.sortOrder {
                return (lhs.startedAt ?? session.startedAt) < (rhs.startedAt ?? session.startedAt)
            }
            return lhs.sortOrder < rhs.sortOrder
        }

        if !inProgressExercises.isEmpty {
            return WorkoutSessionPlan(
                focus: WorkoutSessionFocus.from(title: session.displayTitle) ?? inferFocus(from: session.sessionExercises),
                title: session.displayTitle,
                rationale: "Active session adjusted during the workout.",
                exercises: sessionExercisePlans(from: inProgressExercises),
                basedOnSessionId: nil,
                basedOnSessionDate: nil,
                isColdStart: false
            )
        }

        if completed.isEmpty {
            return WorkoutSessionPlan(
                focus: nil,
                title: session.displayTitle,
                rationale: "First workout in progress.",
                exercises: [],
                basedOnSessionId: nil,
                basedOnSessionDate: nil,
                isColdStart: true
            )
        }

        let focus = WorkoutSessionFocus.from(title: session.title) ?? inferFocus(from: session.sessionExercises)
        let referenceSession = completed.first { classify(session: $0) == focus }
        return WorkoutSessionPlan(
            focus: focus,
            title: session.displayTitle,
            rationale: "Active session.",
            exercises: referenceSession.map { exercisePlans(from: $0) } ?? [],
            basedOnSessionId: referenceSession?.id,
            basedOnSessionDate: referenceSession?.startedAt,
            isColdStart: false
        )
    }

    @MainActor
    static func planForRoutineDay(_ routineDay: WorkoutRoutineDay, modelContainer: ModelContainer) -> WorkoutSessionPlan {
        let context = ModelContext(modelContainer)
        let completed = fetchCompletedSessions(context: context)
        let title = routineDisplayTitle(routineDay.title)
        let referenceSession = completed.first {
            titleMatches($0.displayTitle, routineDay.title)
        }

        return WorkoutSessionPlan(
            focus: WorkoutSessionFocus.from(title: title),
            title: title,
            rationale: referenceSession.map {
                "Routine selected manually. Targets from last \(title) on \(formatDate($0.startedAt))."
            } ?? "Routine selected manually. First pass through \(title).",
            exercises: routineExercisePlans(from: routineDay, referenceSession: referenceSession),
            basedOnSessionId: referenceSession?.id,
            basedOnSessionDate: referenceSession?.startedAt,
            isColdStart: false
        )
    }

    // MARK: - Rotation

    static func nextFocus(after last: WorkoutSessionFocus?) -> WorkoutSessionFocus {
        guard let last else { return .fullBody }
        switch last {
        case .push: return .pull
        case .pull: return .legs
        case .legs: return .push
        case .upper: return .lower
        case .lower: return .upper
        case .fullBody: return .push
        }
    }

    private static func inferNextFocus(from recentSessions: [WorkoutSession]) -> WorkoutSessionFocus {
        let recentFocuses = recentSessions.map { classify(session: $0) }
        guard let last = recentFocuses.first else { return .fullBody }

        let focusSet = Set(recentFocuses)
        if focusSet.isSubset(of: Set<WorkoutSessionFocus>([.upper, .lower])) {
            return last == .upper ? .lower : .upper
        }

        if focusSet.contains(.push) || focusSet.contains(.pull) || focusSet.contains(.legs) {
            switch last {
            case .push:
                return .pull
            case .pull:
                return .legs
            case .legs:
                return .push
            case .fullBody:
                return .push
            case .upper:
                return .lower
            case .lower:
                return .upper
            }
        }

        return last == .fullBody ? .fullBody : nextFocus(after: last)
    }

    // MARK: - Classification

    static func classify(session: WorkoutSession) -> WorkoutSessionFocus {
        if let fromTitle = WorkoutSessionFocus.from(title: session.title) {
            return fromTitle
        }
        return inferFocus(from: session.sessionExercises)
    }

    static func inferFocus(from sessionExercises: [SessionExercise]) -> WorkoutSessionFocus {
        var pushVotes = 0
        var pullVotes = 0
        var legVotes = 0

        for sessionExercise in sessionExercises {
            guard let name = sessionExercise.exercise?.name else { continue }
            switch classifyExerciseName(name) {
            case .push: pushVotes += 1
            case .pull: pullVotes += 1
            case .legs: legVotes += 1
            case .unknown: break
            }
        }

        let maxVotes = max(pushVotes, pullVotes, legVotes)
        guard maxVotes > 0 else { return .fullBody }

        if pushVotes > 0, pullVotes > 0, legVotes > 0 {
            return .fullBody
        }
        if pushVotes > 0, pullVotes > 0 {
            return .upper
        }
        if legVotes > 0, pushVotes == 0, pullVotes == 0 {
            return .lower
        }

        if pushVotes == maxVotes { return .push }
        if pullVotes == maxVotes { return .pull }
        return .legs
    }

    private enum ExerciseMovement {
        case push
        case pull
        case legs
        case unknown
    }

    private static func classifyExerciseName(_ name: String) -> ExerciseMovement {
        let normalized = name.lowercased()

        let legKeywords = [
            "squat", "lunge", "leg press", "leg curl", "leg extension", "calf",
            "hamstring", "quad", "glute", "hip thrust", "rdl", "romanian deadlift",
            "split squat", "step-up", "step up", "hack squat",
        ]
        if legKeywords.contains(where: { normalized.contains($0) }) {
            return .legs
        }

        let pullKeywords = [
            "row", "pull-up", "pull up", "pullup", "chin-up", "chin up", "lat ",
            "lat pulldown", "pulldown", "face pull", "curl", "bicep", "shrug",
            "deadlift", "back extension",
        ]
        if pullKeywords.contains(where: { normalized.contains($0) }) {
            return .pull
        }

        let pushKeywords = [
            "bench", "press", "push-up", "push up", "pushup", "dip", "fly",
            "tricep", "shoulder", "overhead", "incline", "decline", "chest",
            "lateral raise", "front raise",
        ]
        if pushKeywords.contains(where: { normalized.contains($0) }) {
            return .push
        }

        return .unknown
    }

    // MARK: - History

    @MainActor
    private static func fetchCompletedSessions(context: ModelContext) -> [WorkoutSession] {
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "completed" },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = historyLimit
        return context.fetchReportingFailure(descriptor)
    }

    @MainActor
    private static func fetchRoutineDays(context: ModelContext) -> [WorkoutRoutineDay] {
        let descriptor = FetchDescriptor<WorkoutRoutineDay>(
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        return context.fetchReportingFailure(descriptor)
    }

    private static func routineNextSessionPlan(
        routineDays: [WorkoutRoutineDay],
        completedSessions: [WorkoutSession]
    ) -> WorkoutSessionPlan {
        let nextDay = nextRoutineDay(routineDays: routineDays, completedSessions: completedSessions)
        let referenceSession = completedSessions.first {
            titleMatches($0.displayTitle, nextDay.title)
        }
        let title = routineDisplayTitle(nextDay.title)

        return WorkoutSessionPlan(
            focus: WorkoutSessionFocus.from(title: title),
            title: title,
            rationale: referenceSession.map {
                "Routine from onboarding. Targets from last \(title) on \(formatDate($0.startedAt))."
            } ?? "Routine from onboarding. First pass through \(title).",
            exercises: routineExercisePlans(from: nextDay, referenceSession: referenceSession),
            basedOnSessionId: referenceSession?.id,
            basedOnSessionDate: referenceSession?.startedAt,
            isColdStart: false
        )
    }

    private static func nextRoutineDay(
        routineDays: [WorkoutRoutineDay],
        completedSessions: [WorkoutSession]
    ) -> WorkoutRoutineDay {
        guard let lastSession = completedSessions.first,
              let lastIndex = routineDays.firstIndex(where: {
                  titleMatches($0.title, lastSession.displayTitle)
              }) else {
            return routineDays[0]
        }

        let nextIndex = (lastIndex + 1) % routineDays.count
        return routineDays[nextIndex]
    }

    private static func routineDisplayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let dayPrefixRange = trimmed.range(
            of: #"^day\s+\d+\s*(?:[-:–—]\s*)?"#,
            options: [.regularExpression, .caseInsensitive]
        ) else {
            return trimmed.isEmpty ? "Workout" : trimmed
        }

        let display = trimmed[dayPrefixRange.upperBound...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? "Workout" : display
    }

    private static func titleMatches(_ lhs: String, _ rhs: String) -> Bool {
        normalizedName(lhs) == normalizedName(rhs)
            || normalizedName(routineDisplayTitle(lhs)) == normalizedName(routineDisplayTitle(rhs))
    }

    private static func routineExercisePlans(
        from routineDay: WorkoutRoutineDay,
        referenceSession: WorkoutSession?
    ) -> [WorkoutExercisePlan] {
        let referencePlans = referenceSession.map { exercisePlans(from: $0) } ?? []

        return routineDay.exercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { routineExercise in
                guard let exercise = routineExercise.exercise else { return nil }
                let reference = referencePlans.first { plan in
                    plan.exerciseId == exercise.id
                        || normalizedName(plan.exerciseName) == normalizedName(exercise.name)
                }

                return WorkoutExercisePlan(
                    exerciseId: exercise.id,
                    exerciseName: exercise.name,
                    sets: reference?.sets ?? [],
                    repRange: WorkoutRepRange.defaultRange(for: exercise.name)
                )
            }
    }

    private static func exercisePlans(from session: WorkoutSession) -> [WorkoutExercisePlan] {
        session.sessionExercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .compactMap { sessionExercisePlan(from: $0) }
    }

    private static func sessionExercisePlans(from sessionExercises: [SessionExercise]) -> [WorkoutExercisePlan] {
        sessionExercises.compactMap { sessionExercisePlan(from: $0) }
    }

    private static func sessionExercisePlan(from sessionExercise: SessionExercise) -> WorkoutExercisePlan? {
        guard let exercise = sessionExercise.exercise else { return nil }
        let sets = sessionExercise.sets
            .sorted { $0.setNumber < $1.setNumber }
            .map { WorkoutSetTarget(reps: $0.reps, weightLb: $0.weightLb) }
        return WorkoutExercisePlan(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            sets: sets,
            repRange: WorkoutRepRange.defaultRange(for: exercise.name)
        )
    }

    private static func buildRationale(
        nextFocus: WorkoutSessionFocus,
        lastSession: WorkoutSession?,
        lastFocus: WorkoutSessionFocus?,
        referenceSession: WorkoutSession?
    ) -> String {
        guard let lastSession, let lastFocus else {
            return "No completed sessions yet."
        }

        let lastTitle = lastSession.displayTitle
        let lastDate = formatDate(lastSession.startedAt)

        if lastFocus == nextFocus {
            return "Last workout was also \(lastTitle) on \(lastDate). Repeating \(nextFocus.displayTitle) with prior targets."
        }

        var rationale = "Last workout was \(lastTitle) on \(lastDate). Rotation → \(nextFocus.displayTitle) today."
        if referenceSession == nil {
            rationale += " No prior \(nextFocus.displayTitle) on record — build from catalog or recent exercises."
        }
        return rationale
    }

    private static func formatDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private static func normalizedName(_ name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}

import ActivityKit
import Foundation

@MainActor
enum HarnessWorkoutLiveActivityManager {
    static func sync(activeSession: WorkoutSession?, currentExerciseID: UUID? = nil) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        Task {
            if let activeSession {
                await upsertActivity(for: activeSession, currentExerciseID: currentExerciseID)
            } else {
                await endAllActivities()
            }
        }
    }

    private static func upsertActivity(for session: WorkoutSession, currentExerciseID: UUID?) async {
        let attributes = HarnessWorkoutLiveActivityAttributes(sessionID: session.id.uuidString)
        let state = makeContentState(for: session, currentExerciseID: currentExerciseID)

        if let existing = Activity<HarnessWorkoutLiveActivityAttributes>.activities.first(where: {
            $0.attributes.sessionID == session.id.uuidString
        }) {
            await existing.update(ActivityContent(state: state, staleDate: nil))
        } else {
            do {
                _ = try Activity.request(
                    attributes: attributes,
                    content: ActivityContent(state: state, staleDate: nil),
                    pushType: nil
                )
            } catch {
                // The workout remains fully usable when Live Activities are unavailable.
            }
        }

        for activity in Activity<HarnessWorkoutLiveActivityAttributes>.activities
        where activity.attributes.sessionID != session.id.uuidString {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func endAllActivities() async {
        for activity in Activity<HarnessWorkoutLiveActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func makeContentState(
        for session: WorkoutSession,
        currentExerciseID: UUID?
    ) -> HarnessWorkoutLiveActivityAttributes.ContentState {
        let exercises = session.sessionExercises
        let currentExercise = exercises.first { $0.id == currentExerciseID }
            ?? exercises.max {
                activityDate(for: $0, sessionStart: session.startedAt)
                    < activityDate(for: $1, sessionStart: session.startedAt)
            }
        let loggedSets = currentExercise?.sets
            .sorted {
                $0.setNumber == $1.setNumber
                    ? $0.loggedAt < $1.loggedAt
                    : $0.setNumber < $1.setNumber
            }
            .map {
                HarnessWorkoutLiveActivityAttributes.LoggedSetSummary(
                    setNumber: $0.setNumber,
                    reps: $0.reps,
                    weightText: formatPounds($0.weightLb)
                )
            } ?? []

        return HarnessWorkoutLiveActivityAttributes.ContentState(
            sessionTitle: session.displayTitle,
            currentExercise: currentExercise?.exercise?.name,
            loggedSets: loggedSets,
            startedAt: session.startedAt
        )
    }

    private static func activityDate(for exercise: SessionExercise, sessionStart: Date) -> Date {
        exercise.sets.map(\.loggedAt).max() ?? exercise.startedAt ?? sessionStart
    }

    private static func formatPounds(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }
}

import ActivityKit
import Foundation

nonisolated struct HarnessWorkoutLiveActivityAttributes: ActivityAttributes {
    struct LoggedSetSummary: Codable, Hashable {
        var setNumber: Int
        var reps: Int
        var weightText: String
    }

    struct ContentState: Codable, Hashable {
        var sessionTitle: String
        var currentExercise: String?
        var loggedSets: [LoggedSetSummary]?
        var startedAt: Date
    }

    var sessionID: String
}

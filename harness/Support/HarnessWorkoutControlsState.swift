import Foundation
import Observation

@Observable
@MainActor
final class HarnessWorkoutControlsState {
    var draftReps = ""
    var draftWeight = ""

    func resetDraft(reps: Int?, weightLb: Double?) {
        draftReps = reps.map(String.init) ?? ""
        draftWeight = weightLb.map(Self.formatPounds) ?? ""
    }

    static func formatPounds(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }
}

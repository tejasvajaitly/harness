import ActivityKit
import SwiftUI
import WidgetKit

private let maxWorkoutLiveActivityDuration: TimeInterval = 8 * 60 * 60

private enum LiveActivityStyle {
    static let primaryText = Color.white.opacity(0.92)
    static let secondaryText = Color.white.opacity(0.46)
    static let rowBackground = Color.white.opacity(0.08)
}

@main
struct HarnessLiveActivityWidgetBundle: WidgetBundle {
    var body: some Widget {
        HarnessWorkoutLiveActivityWidget()
    }
}

struct HarnessWorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HarnessWorkoutLiveActivityAttributes.self) { context in
            LockScreenWorkoutView(context: context)
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ExpandedWorkoutBrand()
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ExpandedWorkoutTimer(
                        startedAt: context.state.startedAt
                    )
                }

                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedWorkoutPlanPanel(
                        sessionTitle: context.state.sessionTitle,
                        currentExercise: context.state.currentExercise
                    )
                }
            } compactLeading: {
                CompactWorkoutStatus()
            } compactTrailing: {
                CompactWorkoutTimer(startedAt: context.state.startedAt)
            } minimal: {
                MinimalWorkoutStatus()
            }
        }
    }
}

private struct CompactWorkoutStatus: View {
    var body: some View {
        HarnessWorkoutLogo(size: 14)
            .accessibilityLabel("Active workout")
    }
}

private struct CompactWorkoutTimer: View {
    let startedAt: Date

    var body: some View {
        liveTimer(
            from: startedAt,
            font: .caption2.monospacedDigit().weight(.semibold),
            durationLimit: maxWorkoutLiveActivityDuration,
            showsHours: false
        )
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(width: 42, alignment: .trailing)
        .accessibilityLabel("Workout timer")
    }
}

private struct MinimalWorkoutStatus: View {
    var body: some View {
        HarnessWorkoutLogo(size: 14)
            .accessibilityLabel("Active workout")
    }
}

private struct HarnessWorkoutLogo: View {
    let size: CGFloat

    var body: some View {
        Image("MarsLogo")
            .resizable()
            .renderingMode(.original)
            .widgetAccentedRenderingMode(.fullColor)
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

private struct ExpandedWorkoutBrand: View {
    var body: some View {
        HStack(spacing: 5) {
            HarnessWorkoutLogo(size: 14)

            Text("Harness")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LiveActivityStyle.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.86)
        }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 2)
            .padding(.top, 1)
            .accessibilityLabel("Harness workout")
    }
}

private struct ExpandedWorkoutTimer: View {
    let startedAt: Date

    var body: some View {
        liveTimer(
            from: startedAt,
            font: .system(size: 12, weight: .semibold, design: .monospaced),
            durationLimit: maxWorkoutLiveActivityDuration,
            showsHours: false
        )
        .foregroundStyle(LiveActivityStyle.primaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .frame(maxWidth: 54, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.trailing, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Active workout timer")
    }
}

private struct ExpandedWorkoutPlanPanel: View {
    let sessionTitle: String
    let currentExercise: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(sessionTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LiveActivityStyle.secondaryText)
                .lineLimit(1)

            Text(currentExercise ?? "Workout in progress")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LiveActivityStyle.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .workoutLiveActivityGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 1)
        .padding(.top, 1)
        .accessibilityElement(children: .combine)
    }

}

private struct ExpandedWorkoutSetRow: View {
    let set: HarnessWorkoutLiveActivityAttributes.LoggedSetSummary

    var body: some View {
        HStack(spacing: 7) {
            Text("S\(set.setNumber)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(LiveActivityStyle.secondaryText)
                .frame(width: 22, alignment: .leading)

            Text("\(set.reps) x \(set.weightText) lb")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(LiveActivityStyle.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(LiveActivityStyle.rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private extension View {
    @ViewBuilder
    func workoutLiveActivityGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular.tint(.white.opacity(0.06)), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

private struct LockScreenWorkoutView: View {
    let context: ActivityViewContext<HarnessWorkoutLiveActivityAttributes>

    private var loggedSets: [HarnessWorkoutLiveActivityAttributes.LoggedSetSummary] {
        context.state.loggedSets ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(context.state.sessionTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(LiveActivityStyle.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                liveTimer(from: context.state.startedAt)
                    .foregroundStyle(LiveActivityStyle.secondaryText)
            }

            Text(context.state.currentExercise ?? "Workout in progress")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(LiveActivityStyle.primaryText)
                .lineLimit(1)

            if !loggedSets.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(loggedSets.suffix(3)), id: \.setNumber) { set in
                        ExpandedWorkoutSetRow(set: set)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

}

@ViewBuilder
private func liveTimer(
    from startedAt: Date,
    font: Font = .subheadline.monospacedDigit(),
    durationLimit: TimeInterval = maxWorkoutLiveActivityDuration,
    showsHours: Bool = true
) -> some View {
    Text(
        timerInterval: startedAt ... startedAt.addingTimeInterval(durationLimit),
        pauseTime: nil,
        countsDown: false,
        showsHours: showsHours
    )
    .font(font)
}

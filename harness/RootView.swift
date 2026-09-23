// xcode: set sdk=iOS

import SwiftUI
import SwiftData

/// Post-authentication shell for workout, history, and data management.
struct RootView: View {
    @Query(sort: \OnboardingState.updatedAt, order: .reverse) private var onboardingStates: [OnboardingState]
    @Query(filter: #Predicate<WorkoutSession> { $0.status == "inProgress" }) private var activeSessions: [WorkoutSession]
    @State private var selectedSection = AppSection.today

    var body: some View {
        if onboardingStates.first?.isCompleted == true {
            TabView(selection: $selectedSection) {
                Tab("Today", systemImage: "circle.fill", value: .today) {
                    AssistantHomeView()
                }

                Tab("History", systemImage: "clock", value: .history) {
                    WorkoutHistoryView()
                }

                Tab("Data", systemImage: "externaldrive", value: .data) {
                    NavigationStack { DataBackupView() }
                }
            }
            .toolbar(activeSessions.isEmpty ? .visible : .hidden, for: .tabBar)
        } else {
            OnboardingFlowView()
        }
    }
}

private enum AppSection: Hashable {
    case today
    case history
    case data
}

private struct WorkoutHistoryView: View {
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "completed" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    ) private var sessions: [WorkoutSession]

    var body: some View {
        NavigationStack {
            List(sessions) { session in
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.displayTitle)
                        .font(HarnessTheme.bodyFont(16, weight: .semibold))
                    Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(HarnessTheme.captionFont(12, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                }
                .listRowBackground(HarnessTheme.background)
            }
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "clock")
                }
            }
            .scrollContentBackground(.hidden)
            .background(HarnessTheme.background)
            .navigationTitle("History")
        }
    }
}

#Preview {
    let coordinator = HarnessAppCoordinator.previewReady()
    RootView()
        .environment(coordinator)
        .environment(coordinator.auth)
        .modelContainer(try! HarnessModelContainer.make(inMemory: true))
}

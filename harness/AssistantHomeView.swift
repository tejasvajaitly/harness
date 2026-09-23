import SwiftData
import SwiftUI

struct AssistantHomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "inProgress" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var activeSessions: [WorkoutSession]
    @Query(sort: \WorkoutRoutineDay.sortOrder) private var routineDays: [WorkoutRoutineDay]
    @Query(
        filter: #Predicate<WorkoutSession> { $0.status == "completed" },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    )
    private var completedSessions: [WorkoutSession]
    @Environment(HarnessAuthenticationService.self) private var auth
    @State private var workoutControlsState = HarnessWorkoutControlsState()
    @State private var restoredSessionID: UUID?
    @State private var completedSessionSummary: CompletedSessionSummary?
    @State private var homeCoachText: String?
    @State private var loadedHomeCoachContext: String?
    @State private var endingSessionID: UUID?
    @State private var isLoggingOut = false
    @State private var isShowingStartOptions = false
    @State private var selectedStartRoutineDayID: UUID?
    @State private var selectedCustomStartPlan: WorkoutSessionPlan?
    @State private var activeCustomSessionID: UUID?
    @State private var activeCustomSessionPlan: WorkoutSessionPlan?
    @State private var cachedActiveSessionPlan: WorkoutSessionPlan?
    @State private var persistenceError: String?

    var body: some View {
        NavigationStack {
            workoutScreen
            .alert("Harness", isPresented: Binding(
                get: { persistenceError != nil },
                set: { if !$0 { persistenceError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(persistenceError ?? "")
            }
            .onAppear(perform: restoreActiveSessionIfNeeded)
            .sheet(isPresented: $isShowingStartOptions) {
                StartWorkoutOptionsSheet(
                    routineDays: routineDays,
                    selectedRoutineDayID: selectedStartRoutineDayID,
                    isCustomSelected: selectedCustomStartPlan != nil,
                    onSelectWorkout: { routineDay in
                        selectedStartRoutineDayID = routineDay.id
                        selectedCustomStartPlan = nil
                        isShowingStartOptions = false
                    },
                    onUseCustomWorkout: { plan in
                        selectedCustomStartPlan = plan
                        selectedStartRoutineDayID = nil
                        isShowingStartOptions = false
                    },
                    onDeletedSession: handleDeletedSession
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationCornerRadius(24)
                .presentationBackground(HarnessTheme.background)
            }
        }
        .background(HarnessTheme.background.ignoresSafeArea(.container, edges: .all))
        .preferredColorScheme(.dark)
        .task(id: liveActivitySyncKey) {
            HarnessWorkoutLiveActivityManager.sync(activeSession: activeSession)
        }
    }

    private var activeSession: WorkoutSession? {
        activeSessions.first
    }

    private var liveActivitySyncKey: String {
        activeSession?.id.uuidString ?? "none"
    }

    @ViewBuilder
    private var workoutScreen: some View {
        switch workoutPresentation {
        case .recap(let summary):
            completedSessionView(summary)
        case .active(let activeSession):
            activeSessionScreen(activeSession: activeSession)
                .onChange(of: activeSession.id) { restoreActiveSessionIfNeeded() }
        case .start:
            StartSessionGate(
                plan: startSessionPlan,
                coachText: homeCoachText,
                isLoggingOut: isLoggingOut,
                onStart: { Task { await startSessionFromGate() } },
                onShowOptions: { isShowingStartOptions = true },
                onLogout: logout
            )
            .onAppear(perform: restoreActiveSessionIfNeeded)
            .task(id: homeCoachContext) {
                await loadHomeCoachText(context: homeCoachContext)
            }
        }
    }

    private var workoutPresentation: WorkoutPresentation {
        if let completedSessionSummary { return .recap(completedSessionSummary) }
        if let activeSession { return .active(activeSession) }
        return .start
    }

    private func completedSessionView(_ summary: CompletedSessionSummary) -> some View {
        CompletedSessionGate(
            summary: summary,
            onResume: { resumeCompletedSession(summary.id) },
            onExit: dismissCompletedSession
        )
        .id(summary.id)
        .transition(completedSessionTransition)
        .zIndex(40)
    }

    private var completedSessionTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .move(edge: .bottom).combined(with: .opacity)
    }

    private var selectedStartRoutineDay: WorkoutRoutineDay? {
        guard let selectedStartRoutineDayID else { return nil }
        return routineDays.first { $0.id == selectedStartRoutineDayID }
    }

    private var startSessionPlan: WorkoutSessionPlan {
        if let selectedCustomStartPlan {
            return selectedCustomStartPlan
        }
        if let selectedStartRoutineDay {
            return WorkoutSessionEngine.planForRoutineDay(selectedStartRoutineDay, modelContainer: modelContext.container)
        }
        return WorkoutSessionEngine.planNextSession(modelContainer: modelContext.container)
    }

    private var homeCoachContext: String {
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: .now)
        let sessions = completedSessions.filter { session in
            week?.contains(session.endedAt ?? session.startedAt) == true
        }
        let planned = routineDays
            .sorted { $0.sortOrder < $1.sortOrder }
            .map(\.title)
            .joined(separator: "\n")
        let completed = sessions.map { session in
            "\((session.endedAt ?? session.startedAt).formatted(date: .abbreviated, time: .omitted)): \(session.displayTitle)"
        }.joined(separator: "\n")

        return """
        Today: \(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
        Planned routine entries this week (\(routineDays.count)):
        \(planned.isEmpty ? "None" : planned)
        Completed sessions this week (\(sessions.count)):
        \(completed.isEmpty ? "None" : completed)
        Completed today: \(sessions.filter { calendar.isDateInToday($0.endedAt ?? $0.startedAt) }.count)
        Next workout: \(startSessionPlan.title)
        """
    }

    private func loadHomeCoachText(context: String) async {
        guard loadedHomeCoachContext != context else { return }
        loadedHomeCoachContext = context
        homeCoachText = nil

        let system = """
        Write the short coaching note shown on a gym app's home screen. Return only the note: plain text, no heading, quotes, markdown, or emoji.

        Use only the supplied facts. Each planned routine entry represents one planned workout for this calendar week. Treat obviously equivalent titles such as "Day 1 — Push" and "Push Day" as the same workout, but never invent a schedule, workout, count, result, or recovery need.

        Write one or two natural sentences, 8–32 words total. Sound warm, specific, understated, and human—not like a notification, report, or motivational poster. If a workout was completed today, acknowledge it. If workouts remain, briefly name the progress and what remains. If the week's plan is complete, celebrate that and make rest feel earned. If nothing has been completed, gently orient the user to what is next.

        Never shame, pressure, prescribe recovery, mention databases or calculations, refer to buttons, or use phrases such as "start anyway", "stay on track", "no excuses", or "crush it". Avoid generic filler when a specific fact is available.
        """

        do {
            let client = HarnessBackendChatClient()
            let reply = try await client.streamPlainReply(
                userText: context,
                system: system,
                chatID: "harness-home-coach"
            )
            guard !Task.isCancelled, loadedHomeCoachContext == context else { return }
            homeCoachText = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            // The plan remains fully usable when coaching copy is unavailable.
            if loadedHomeCoachContext == context {
                loadedHomeCoachContext = nil
            }
        }
    }

    private func activeSessionScreen(activeSession: WorkoutSession) -> some View {
        ZStack(alignment: .bottom) {
            HarnessTheme.background
                .ignoresSafeArea()

            activeSessionControls(activeSession)
                .frame(maxWidth: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .harnessScreen()
        .toolbar(.hidden, for: .navigationBar)
        .animation(
            reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.88),
            value: activeSession.id
        )
    }

    private func activeSessionControls(_ activeSession: WorkoutSession) -> some View {
        HarnessActiveSessionBanner(
            session: activeSession,
            plan: planForActiveSession(activeSession),
            controlsState: workoutControlsState,
            onStop: { endActiveSession(activeSession) }
        )
        .padding(.vertical, 12)
    }

    private func endActiveSession(_ session: WorkoutSession) {
        guard endingSessionID != session.id else { return }
        endingSessionID = session.id

        activeCustomSessionID = nil
        activeCustomSessionPlan = nil
        cachedActiveSessionPlan = nil

        let endedAt = Date.now
        let summary = CompletedSessionSummary(
            session: session,
            endedAt: endedAt,
            modelContainer: modelContext.container
        )
        do {
            try HarnessWorkoutSessionLifecycle.endSession(session, in: modelContext)
            completedSessionSummary = summary
            restoredSessionID = nil
        } catch {
            modelContext.rollback()
            persistenceError = "The workout could not be saved. Nothing was deleted. \(error.localizedDescription)"
        }
        endingSessionID = nil
    }

    private func dismissCompletedSession() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
            completedSessionSummary = nil
        }
        restoreActiveSessionIfNeeded()
    }

    private func resumeCompletedSession(_ id: UUID) {
        guard let session = completedSessions.first(where: { $0.id == id }) else { return }
        do {
            guard try HarnessWorkoutSessionLifecycle.resumeSession(session, in: modelContext) else {
                persistenceError = "End the active workout before resuming another one."
                return
            }
        } catch {
            modelContext.rollback()
            persistenceError = "The workout could not be resumed. \(error.localizedDescription)"
            return
        }
        completedSessionSummary = nil
        restoredSessionID = nil
        cachedActiveSessionPlan = WorkoutSessionEngine.planDuringActiveSession(
            session,
            modelContainer: modelContext.container
        )
        restoreActiveSessionIfNeeded()
    }

    private func restoreActiveSessionIfNeeded() {
        guard let activeSession else {
            restoredSessionID = nil
            return
        }
        guard restoredSessionID != activeSession.id else { return }

        cachedActiveSessionPlan = activeCustomSessionID == activeSession.id
            ? activeCustomSessionPlan
            : cachedActiveSessionPlan ?? WorkoutSessionEngine.planDuringActiveSession(
                activeSession,
                modelContainer: modelContext.container
            )
        restoredSessionID = activeSession.id
    }

    private func logout() {
        guard !isLoggingOut else { return }
        isLoggingOut = true

        Task {
            let didSignOut = await auth.signOut()
            if !didSignOut {
                persistenceError = auth.errorMessage ?? "Could not log out. Try again."
            }
            isLoggingOut = false
        }
    }

    private func handleDeletedSession(id: UUID) {
        let shouldClearWorkoutState = restoredSessionID == id
            || activeCustomSessionID == id
            || completedSessionSummary?.id == id
            || activeSession?.id == id
        if restoredSessionID == id {
            restoredSessionID = nil
        }
        if activeCustomSessionID == id {
            activeCustomSessionID = nil
            activeCustomSessionPlan = nil
        }
        if completedSessionSummary?.id == id {
            completedSessionSummary = nil
        }
        if shouldClearWorkoutState {
            cachedActiveSessionPlan = nil
            workoutControlsState.resetDraft(reps: nil, weightLb: nil)
            HarnessWorkoutLiveActivityManager.sync(activeSession: nil)
        }
    }

    private func startSessionFromGate() async {
        completedSessionSummary = nil
        let plan = startSessionPlan
        let customPlan = selectedCustomStartPlan
        do {
            let session = try HarnessWorkoutSessionLifecycle.startSession(plan: plan, in: modelContext)
            restoredSessionID = session.id
            cachedActiveSessionPlan = plan
            selectedStartRoutineDayID = nil
            selectedCustomStartPlan = nil
            if let customPlan {
                activeCustomSessionID = session.id
                activeCustomSessionPlan = customPlan
            } else {
                activeCustomSessionID = nil
                activeCustomSessionPlan = nil
            }
        } catch {
            modelContext.rollback()
            persistenceError = "The workout could not be started. \(error.localizedDescription)"
        }
    }

    private func planForActiveSession(_ session: WorkoutSession) -> WorkoutSessionPlan {
        if activeCustomSessionID == session.id, let activeCustomSessionPlan {
            return activeCustomSessionPlan
        }
        if restoredSessionID == session.id, let cachedActiveSessionPlan {
            return cachedActiveSessionPlan
        }
        return WorkoutSessionEngine.planDuringActiveSession(session, modelContainer: modelContext.container)
    }

}

private enum WorkoutPresentation {
    case start
    case active(WorkoutSession)
    case recap(CompletedSessionSummary)
}

private struct StartSessionGate: View {
    let plan: WorkoutSessionPlan
    let coachText: String?
    let isLoggingOut: Bool
    let onStart: () -> Void
    let onShowOptions: () -> Void
    let onLogout: () -> Void

    var body: some View {
        ZStack {
            Image("HomeStartBackground")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.34), location: 0.0),
                            .init(color: .black.opacity(0.42), location: 0.48),
                            .init(color: .black.opacity(0.70), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Spacer(minLength: 0)

                    HomeLogoutButton(isLoggingOut: isLoggingOut, action: onLogout)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .zIndex(20)

            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center, spacing: 12) {
                    Text(plan.title)
                        .font(HarnessTheme.sessionDetailsFont(42))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.74)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 12)

                    Button(action: onShowOptions) {
                        Image("ProfileAvatar")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Workout options")
                }

                if let coachText, !coachText.isEmpty {
                    Text(coachText)
                        .font(HarnessTheme.bodyFont(15, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(5)
                        .lineLimit(4)
                        .minimumScaleFactor(0.86)
                } else if !plan.exercises.isEmpty {
                    Text(plan.exercises.map(\.exerciseName).joined(separator: "\n"))
                        .font(HarnessTheme.bodyFont(15, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(5)
                        .minimumScaleFactor(0.86)
                }

                VStack(spacing: 12) {
                    Button(action: onStart) {
                        Text("Start session")
                            .font(HarnessTheme.bodyFont(17, weight: .semibold))
                            .foregroundStyle(HarnessTheme.textPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, 28)
                            .frame(height: 56)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .accessibilityLabel("Start \(plan.title)")

                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
            .frame(maxWidth: 430, alignment: .leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .harnessScreen()
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct StartWorkoutOptionsSheet: View {
    let routineDays: [WorkoutRoutineDay]
    let selectedRoutineDayID: UUID?
    let isCustomSelected: Bool
    let onSelectWorkout: (WorkoutRoutineDay) -> Void
    let onUseCustomWorkout: (WorkoutSessionPlan) -> Void
    let onDeletedSession: (UUID) -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Workout")
                    .font(HarnessTheme.sessionDetailsFont(34))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .padding(.bottom, 4)

                NavigationLink {
                    WorkoutStartChooserView(
                        routineDays: routineDays,
                        selectedRoutineDayID: selectedRoutineDayID,
                        isCustomSelected: isCustomSelected,
                        onSelect: onSelectWorkout,
                        onUseCustom: onUseCustomWorkout
                    )
                } label: {
                    StartWorkoutOptionLabel(title: "Change workout")
                }

                NavigationLink {
                    RoutineMuscleGroupsView(routineDays: routineDays)
                } label: {
                    StartWorkoutOptionLabel(title: "Exercises")
                }

                NavigationLink {
                    WorkoutPlanLibraryView()
                } label: {
                    StartWorkoutOptionLabel(title: "Edit plans")
                }

                NavigationLink {
                    SessionsLibraryView(onDeletedSession: onDeletedSession)
                } label: {
                    StartWorkoutOptionLabel(title: "Sessions")
                }

                NavigationLink {
                    DataBackupView()
                } label: {
                    StartWorkoutOptionLabel(title: "Backup & restore")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HarnessTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}

private struct StartWorkoutOptionLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(HarnessTheme.bodyFont(17, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)

            Spacer(minLength: 0)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .accessibilityLabel(title)
    }
}

private struct SessionsLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    let onDeletedSession: (UUID) -> Void

    @State private var pendingDeleteSession: WorkoutSession?
    @State private var errorMessage: String?
    @State private var deletePulse = 0

    var body: some View {
        ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sessions")
                            .font(HarnessTheme.sessionDetailsFont(40))
                            .foregroundStyle(HarnessTheme.textPrimary)

                        Text("\(sessions.count) workout sessions")
                            .font(HarnessTheme.captionFont(12, weight: .semibold))
                            .foregroundStyle(HarnessTheme.textSecondary)
                    }
                    .padding(.top, 24)

                    if sessions.isEmpty {
                        WorkoutPlanEmptyPreview(text: "No workout sessions yet.")
                    } else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(sessions) { session in
                                SessionManagementRow(
                                    session: session,
                                    onResume: { resume(session) },
                                    onDelete: { pendingDeleteSession = session }
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(HarnessTheme.background.ignoresSafeArea())
            .navigationTitle("Sessions")
            .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete this session?",
            isPresented: Binding(
                get: { pendingDeleteSession != nil },
                set: { if !$0 { pendingDeleteSession = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete session", role: .destructive) {
                deletePendingSession()
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteSession = nil
            }
        } message: {
            Text("This deletes the session and all sets logged during it.")
        }
        .alert("Sessions", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: deletePulse)
        .preferredColorScheme(.dark)
    }

    private func deletePendingSession() {
        guard let session = pendingDeleteSession else { return }
        let deletedID = session.id
        pendingDeleteSession = nil
        modelContext.delete(session)

        do {
            try modelContext.save()
            onDeletedSession(deletedID)
            deletePulse += 1
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func resume(_ session: WorkoutSession) {
        do {
            guard try HarnessWorkoutSessionLifecycle.resumeSession(session, in: modelContext) else {
                errorMessage = "End the active workout before resuming another one."
                return
            }
        } catch {
            modelContext.rollback()
            errorMessage = "The workout could not be resumed. \(error.localizedDescription)"
        }
    }
}

private struct SessionManagementRow: View {
    let session: WorkoutSession
    let onResume: () -> Void
    let onDelete: () -> Void

    private var sortedExercises: [SessionExercise] {
        session.sessionExercises.sorted { lhs, rhs in
            if lhs.sortOrder == rhs.sortOrder {
                return (lhs.startedAt ?? session.startedAt) < (rhs.startedAt ?? session.startedAt)
            }
            return lhs.sortOrder < rhs.sortOrder
        }
    }

    private var setCount: Int {
        sortedExercises.reduce(0) { total, exercise in total + exercise.sets.count }
    }

    private var exerciseNamesText: String {
        let names = sortedExercises
            .compactMap { $0.exercise?.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !names.isEmpty else { return "No exercises logged" }
        return names.prefix(3).joined(separator: ", ")
            + (names.count > 3 ? " +\(names.count - 3)" : "")
    }

    private var statusText: String {
        session.status == "inProgress" ? "Active" : "Completed"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(session.displayTitle)
                        .font(HarnessTheme.bodyFont(17, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(statusText)
                        .font(HarnessTheme.captionFont(11, weight: .bold))
                        .foregroundStyle(session.status == "inProgress" ? HarnessTheme.accent : HarnessTheme.textSecondary)
                        .textCase(.uppercase)
                }

                Text(Self.dateFormatter.string(from: session.startedAt))
                    .font(HarnessTheme.captionFont(12, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textSecondary)

                Text("\(sortedExercises.count) exercises / \(setCount) sets")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)

                Text(exerciseNamesText)
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary.opacity(0.88))
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if session.status != "inProgress" {
                Button(action: onResume) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Resume \(session.displayTitle)")
            }

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.red.opacity(0.92))
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(session.displayTitle)")
            .accessibilityHint("Deletes this session and all related sets.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HarnessTheme.surface, in: HarnessTheme.shape)
        .overlay {
            HarnessTheme.shape
                .strokeBorder(HarnessTheme.divider, lineWidth: 1)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}

private struct WorkoutStartChooserView: View {
    let routineDays: [WorkoutRoutineDay]
    let selectedRoutineDayID: UUID?
    let isCustomSelected: Bool
    let onSelect: (WorkoutRoutineDay) -> Void
    let onUseCustom: (WorkoutSessionPlan) -> Void

    private var sortedRoutineDays: [WorkoutRoutineDay] {
        routineDays.sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Text("Choose workout")
                        .font(HarnessTheme.sessionDetailsFont(40))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .padding(.top, 24)

                    NavigationLink {
                        CustomWorkoutBuilderView(onUse: onUseCustom)
                    } label: {
                        WorkoutCustomChoiceRow(isSelected: isCustomSelected)
                    }
                    .buttonStyle(.plain)

                    ForEach(sortedRoutineDays) { day in
                        Button {
                            onSelect(day)
                        } label: {
                            WorkoutStartChoiceRow(
                                day: day,
                                isSelected: day.id == selectedRoutineDayID
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(HarnessTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }
}

private struct WorkoutCustomChoiceRow: View {
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Custom for today")
                    .font(HarnessTheme.bodyFont(18, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)

                Text("Draft a one-off workout")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
            }

            Spacer(minLength: 0)

            if isSelected {
                Text("Selected")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Custom workout for today\(isSelected ? ", selected" : "")")
    }
}

private struct WorkoutStartChoiceRow: View {
    let day: WorkoutRoutineDay
    let isSelected: Bool

    private var summaryText: String {
        let exercises = day.exercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { routineExercise in
                let exerciseName = routineExercise.exercise?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return exerciseName.isEmpty ? routineExercise.plannedName : exerciseName
            }
            .filter { !$0.isEmpty }
        return exercises.prefix(4).joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(day.title)
                    .font(HarnessTheme.bodyFont(18, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(2)

                if !summaryText.isEmpty {
                    Text(summaryText)
                        .font(HarnessTheme.captionFont(12, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            if isSelected {
                Text("Selected")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(day.title)\(isSelected ? ", selected" : "")")
    }
}

private struct CustomWorkoutBuilderView: View {
    @Environment(\.modelContext) private var modelContext

    let onUse: (WorkoutSessionPlan) -> Void

    @State private var instruction = ""
    @State private var draft: WorkoutPlanEditDraft?
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @FocusState private var instructionFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 34) {
                        Text("Custom")
                            .font(HarnessTheme.sessionDetailsFont(40))
                            .foregroundStyle(HarnessTheme.textPrimary)

                        if let draft {
                            WorkoutPlanExerciseList(
                                title: "Preview",
                                subtitle: draft.title,
                                exercises: draft.exercises
                            )
                        } else {
                            WorkoutPlanEmptyPreview(text: "Tell Harness what today needs to be.")
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 26)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                VStack(spacing: 12) {
                    TextEditor(text: $instruction)
                        .font(HarnessTheme.bodyFont(16, weight: .regular))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .focused($instructionFocused)
                        .frame(minHeight: 86, maxHeight: 136)
                        .padding(10)
                        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("30 minutes, upper body, no legs")
                                    .font(HarnessTheme.bodyFont(16, weight: .regular))
                                    .foregroundStyle(HarnessTheme.textSecondary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 18)
                                    .allowsHitTesting(false)
                            }
                        }

                    HStack(spacing: 22) {
                        Spacer(minLength: 0)

                        Button {
                            Task { await draftWorkout() }
                        } label: {
                            Text(isGenerating ? "Drafting" : "Draft")
                                .font(HarnessTheme.bodyFont(15, weight: .semibold))
                                .frame(height: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(canDraft ? HarnessTheme.textPrimary : HarnessTheme.textSecondary)
                        .disabled(!canDraft)

                        Button {
                            if let draft {
                                onUse(plan(from: draft))
                            }
                        } label: {
                            Text("Use")
                                .font(HarnessTheme.bodyFont(15, weight: .semibold))
                                .frame(width: 78, height: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(draft == nil ? HarnessTheme.textSecondary : HarnessTheme.textPrimary)
                        .disabled(draft == nil)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 18)
                .background(.black.opacity(0.94))
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Custom workout", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
        }
        .preferredColorScheme(.dark)
    }

    private var canDraft: Bool {
        !isGenerating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func draftWorkout() async {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isGenerating = true
        do {
            let service = WorkoutPlanEditService()
            draft = try await service.proposeCustomWorkout(
                instruction: trimmed
            )
            instruction = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isGenerating = false
    }

    private func plan(from draft: WorkoutPlanEditDraft) -> WorkoutSessionPlan {
        WorkoutSessionPlan(
            focus: WorkoutSessionFocus.from(title: draft.title),
            title: draft.title,
            rationale: "Custom one-off workout.",
            exercises: draft.exercises.map {
                WorkoutExercisePlan(exerciseId: UUID(), exerciseName: $0, sets: [])
            },
            basedOnSessionId: nil,
            basedOnSessionDate: nil,
            isColdStart: false
        )
    }
}

// MARK: - Workout plan editor

private struct WorkoutPlanLibraryView: View {
    @Query(sort: \WorkoutRoutineDay.sortOrder) private var routineDays: [WorkoutRoutineDay]

    var body: some View {
        ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Text("Plans")
                        .font(HarnessTheme.sessionDetailsFont(44))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .padding(.top, 22)

                    NavigationLink {
                        WholeWorkoutRoutineEditView(routineDays: routineDays)
                    } label: {
                        WholeRoutineRow(dayCount: routineDays.count, exerciseCount: totalExerciseCount)
                    }
                    .buttonStyle(.plain)

                    NavigationLink {
                        RoutineMuscleGroupsView(routineDays: routineDays)
                    } label: {
                        RoutineMuscleGroupsRow()
                    }
                    .buttonStyle(.plain)

                    ForEach(routineDays) { day in
                        NavigationLink {
                            WorkoutPlanEditView(routineDay: day)
                        } label: {
                            WorkoutPlanRow(day: day)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(HarnessTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        .preferredColorScheme(.dark)
    }

    private var totalExerciseCount: Int {
        routineDays.reduce(0) { partial, day in
            partial + day.exercises.count
        }
    }

}

private struct WholeRoutineRow: View {
    let dayCount: Int
    let exerciseCount: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Edit complete routine")
                    .font(HarnessTheme.bodyFont(18, weight: .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)

                Text("\(dayCount) workout days, \(exerciseCount) exercises")
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Edit complete routine, \(dayCount) workout days, \(exerciseCount) exercises")
    }
}

private struct RoutineMuscleGroupsRow: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text("Exercises")
                .font(HarnessTheme.bodyFont(18, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Exercises")
    }
}

private struct RoutineMuscleGroupsView: View {
    let routineDays: [WorkoutRoutineDay]

    private var groups: [RoutineMuscleGroupSection] {
        RoutineMuscleGroupBuilder.groups(from: routineDays)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                Text("Muscle groups")
                    .font(HarnessTheme.sessionDetailsFont(40))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .padding(.top, 26)

                if groups.isEmpty {
                    WorkoutPlanEmptyPreview(text: "No planned exercises yet.")
                } else {
                    ForEach(groups) { group in
                        RoutineMuscleGroupBlock(group: group)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RoutineMuscleGroupBlock: View {
    let group: RoutineMuscleGroupSection

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(group.muscle.displayName)
                .font(HarnessTheme.bodyFont(18, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)

            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(group.exercises) { exercise in
                    RoutineMuscleExerciseRow(exercise: exercise, muscle: group.muscle)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct RoutineMuscleExerciseRow: View {
    let exercise: RoutineMuscleExercise
    let muscle: RoutineMuscleGroup

    var body: some View {
        NavigationLink {
            WorkoutExerciseDatabaseDetailView(exercise: exercise, muscle: muscle)
        } label: {
            HStack {
                Text(exercise.name)
                    .font(HarnessTheme.bodyFont(16, weight: .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(2)

                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(exercise.name)")
    }
}

private struct RoutineMuscleGroupSection: Identifiable {
    let muscle: RoutineMuscleGroup
    let exercises: [RoutineMuscleExercise]

    var id: String { muscle.rawValue }
}

private struct RoutineMuscleExercise: Identifiable {
    let exerciseID: UUID?
    let name: String

    var id: String { exerciseID?.uuidString ?? name.normalizedRoutineExerciseName }
}

private enum RoutineMuscleGroup: String, CaseIterable {
    case forearms
    case biceps
    case triceps
    case shoulders
    case chest
    case abs
    case back
    case hamstrings
    case glutes
    case quads
    case calves

    var displayName: String {
        switch self {
        case .forearms: return "Forearms"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .shoulders: return "Shoulders"
        case .chest: return "Chest"
        case .abs: return "Abs"
        case .back: return "Back"
        case .hamstrings: return "Hamstrings"
        case .glutes: return "Glutes"
        case .quads: return "Quads"
        case .calves: return "Calves"
        }
    }
}

private enum RoutineMuscleGroupBuilder {
    static func groups(from routineDays: [WorkoutRoutineDay]) -> [RoutineMuscleGroupSection] {
        var grouped: [RoutineMuscleGroup: [RoutineMuscleExercise]] = [:]

        for entry in routineExerciseEntries(from: routineDays) {
            for muscle in muscles(for: entry.name, category: entry.category) {
                append(entry, to: muscle, grouped: &grouped)
            }
        }

        return RoutineMuscleGroup.allCases.compactMap { muscle in
            guard let exercises = grouped[muscle], !exercises.isEmpty else { return nil }
            return RoutineMuscleGroupSection(muscle: muscle, exercises: exercises)
        }
    }

    private static func append(
        _ entry: RoutineExerciseEntry,
        to muscle: RoutineMuscleGroup,
        grouped: inout [RoutineMuscleGroup: [RoutineMuscleExercise]]
    ) {
        var exercises = grouped[muscle] ?? []
        let normalizedName = entry.name.normalizedRoutineExerciseName

        if let index = exercises.firstIndex(where: { $0.name.normalizedRoutineExerciseName == normalizedName }) {
            exercises[index] = RoutineMuscleExercise(
                exerciseID: exercises[index].exerciseID ?? entry.exerciseID,
                name: exercises[index].name
            )
        } else {
            exercises.append(RoutineMuscleExercise(
                exerciseID: entry.exerciseID,
                name: entry.name
            ))
        }

        grouped[muscle] = exercises
    }

    private static func routineExerciseEntries(from routineDays: [WorkoutRoutineDay]) -> [RoutineExerciseEntry] {
        routineDays
            .sorted { $0.sortOrder < $1.sortOrder }
            .flatMap { day in
                day.exercises
                    .sorted { $0.sortOrder < $1.sortOrder }
                    .compactMap { routineExercise in
                        let exerciseName = routineExercise.exercise?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let plannedName = routineExercise.plannedName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let name = exerciseName.isEmpty ? plannedName : exerciseName
                        guard !name.isEmpty else { return nil }

                        return RoutineExerciseEntry(
                            exerciseID: routineExercise.exercise?.id,
                            name: name,
                            category: routineExercise.exercise?.category
                        )
                    }
            }
    }

    private static func muscles(for name: String, category: String?) -> [RoutineMuscleGroup] {
        let normalized = name.normalizedRoutineExerciseName
        var muscles: [RoutineMuscleGroup] = []

        if containsAny(normalized, ["wrist", "reverse curl", "farmer"]) {
            muscles.append(.forearms)
        }
        if containsAny(normalized, ["bicep", "curl", "chin-up", "chin up"])
            && !containsAny(normalized, ["leg curl", "wrist", "reverse curl"]) {
            muscles.append(.biceps)
        }
        if containsAny(normalized, ["tricep", "pushdown", "skull crusher", "close-grip", "close grip", "dip"]) {
            muscles.append(.triceps)
        }
        if containsAny(normalized, ["shoulder", "overhead press", "arnold", "lateral raise", "front raise", "rear delt", "reverse pec deck", "face pull", "upright row", "shrug"]) {
            muscles.append(.shoulders)
        }
        if containsAny(normalized, ["bench", "chest", "pec", "push-up", "push up", "fly", "dip"]) {
            muscles.append(.chest)
        }
        if containsAny(normalized, ["crunch", "plank", "sit-up", "sit up", "leg raise", "knee raise", "twist", "wood chop", "ab wheel", "mountain climber", "pallof", "torso"]) {
            muscles.append(.abs)
        }
        if containsAny(normalized, ["pull-up", "pull up", "pulldown", "row", "deadlift", "back extension", "straight-arm", "straight arm"]) {
            muscles.append(.back)
        }
        if containsAny(normalized, ["leg curl", "romanian deadlift", "rdl", "deadlift", "hamstring"]) {
            muscles.append(.hamstrings)
        }
        if containsAny(normalized, ["hip thrust", "glute", "bridge", "abduction", "deadlift", "squat", "leg press", "lunge", "split squat", "step-up", "step up"]) {
            muscles.append(.glutes)
        }
        if containsAny(normalized, ["squat", "leg press", "hack squat", "leg extension", "lunge", "split squat", "step-up", "step up", "wall sit"]) {
            muscles.append(.quads)
        }
        if containsAny(normalized, ["calf"]) {
            muscles.append(.calves)
        }

        if muscles.isEmpty {
            muscles = fallbackMuscles(for: category)
        }

        return muscles
    }

    private static func fallbackMuscles(for category: String?) -> [RoutineMuscleGroup] {
        switch category?.normalizedRoutineExerciseName {
        case "chest":
            return [.chest]
        case "shoulders":
            return [.shoulders]
        case "back":
            return [.back]
        case "core":
            return [.abs]
        case "legs":
            return [.quads, .hamstrings, .glutes]
        case "arms":
            return [.biceps, .triceps, .forearms]
        default:
            return []
        }
    }

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private struct RoutineExerciseEntry {
        let exerciseID: UUID?
        let name: String
        let category: String?
    }
}

private enum ExerciseDetailPanel: Hashable {
    case cue
    case history
}

private struct WorkoutExerciseDatabaseDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var sessionExercises: [SessionExercise]
    @Query private var catalogExercises: [Exercise]

    let exercise: RoutineMuscleExercise
    let muscle: RoutineMuscleGroup

    @State private var pendingDeleteSet: WorkoutSet?
    @State private var errorMessage: String?
    @State private var deletePulse = 0
    @State private var expandedPanel: ExerciseDetailPanel?

    private var catalogExercise: Exercise? {
        if let exerciseID = exercise.exerciseID,
           let match = catalogExercises.first(where: { $0.id == exerciseID }) {
            return match
        }

        return catalogExercises.first {
            $0.name.normalizedRoutineExerciseName == exercise.name.normalizedRoutineExerciseName
        }
    }

    private var matchingSessionExercises: [SessionExercise] {
        sessionExercises.filter { sessionExercise in
            if let exerciseID = exercise.exerciseID {
                return sessionExercise.exercise?.id == exerciseID
            }

            return sessionExercise.exercise?.name.normalizedRoutineExerciseName == exercise.name.normalizedRoutineExerciseName
        }
    }

    private var historyRows: [WorkoutExerciseSetHistoryRow] {
        matchingSessionExercises.flatMap { sessionExercise in
            let session = sessionExercise.session
            let fallbackDate = sessionExercise.startedAt ?? session?.startedAt ?? .distantPast

            return sessionExercise.sets.map { set in
                WorkoutExerciseSetHistoryRow(
                    workoutSet: set,
                    sessionTitle: session?.displayTitle ?? "Workout",
                    sessionDate: session?.startedAt ?? fallbackDate,
                    exerciseStartedAt: sessionExercise.startedAt
                )
            }
        }
        .sorted { lhs, rhs in
            if lhs.workoutSet.loggedAt == rhs.workoutSet.loggedAt {
                return lhs.workoutSet.setNumber > rhs.workoutSet.setNumber
            }
            return lhs.workoutSet.loggedAt > rhs.workoutSet.loggedAt
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(exercise.name)
                        .font(HarnessTheme.sessionDetailsFont(30))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .padding(.top, 10)

                    if let catalogExercise {
                        ExerciseSetupEditView(exercise: catalogExercise, muscle: muscle)
                            .padding(.top, 54)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 110)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let panel = expandedPanel, let catalogExercise {
                detailPanel(panel, exercise: catalogExercise)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 78)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if catalogExercise != nil {
                HStack(spacing: 2) {
                    panelButton(.cue, systemImage: "lightbulb", label: "Technique cue")
                    panelButton(.history, systemImage: "chart.bar.xaxis", label: "Training history")
                }
                .padding(4)
                .background(HarnessTheme.surface, in: Capsule())
                .overlay { Capsule().stroke(HarnessTheme.divider, lineWidth: 1) }
                .padding(.trailing, 18)
                .padding(.bottom, 18)
            }
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Delete this set?",
            isPresented: Binding(
                get: { pendingDeleteSet != nil },
                set: { if !$0 { pendingDeleteSet = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete set", role: .destructive) {
                deletePendingSet()
            }
            Button("Cancel", role: .cancel) {
                pendingDeleteSet = nil
            }
        } message: {
            Text("This removes only this set row for \(exercise.name).")
        }
        .alert("Exercise data", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: deletePulse)
        .animation(.easeOut(duration: 0.18), value: expandedPanel)
        .onDisappear { modelContext.saveReportingFailure() }
    }

    @ViewBuilder
    private func detailPanel(_ panel: ExerciseDetailPanel, exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            switch panel {
            case .cue:
                Text("Technique cue")
                    .font(HarnessTheme.bodyFont(15, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)
                TextField("Add a setup cue", text: setupNotesBinding(for: exercise), axis: .vertical)
                    .font(HarnessTheme.bodyFont(15))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(2...5)
            case .history:
                Text("Recent sets")
                    .font(HarnessTheme.bodyFont(15, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)
                if historyRows.isEmpty {
                    Text("No logged sets yet.")
                        .font(HarnessTheme.bodyFont(14))
                        .foregroundStyle(HarnessTheme.textSecondary)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(historyRows) { row in
                                WorkoutExerciseSetHistoryRowView(row: row) {
                                    pendingDeleteSet = row.workoutSet
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HarnessTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func panelButton(_ panel: ExerciseDetailPanel, systemImage: String, label: String) -> some View {
        Button {
            expandedPanel = expandedPanel == panel ? nil : panel
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(expandedPanel == panel ? HarnessTheme.accent : HarnessTheme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(expandedPanel == panel ? "Expanded" : "Collapsed")
    }

    private func setupNotesBinding(for exercise: Exercise) -> Binding<String> {
        Binding {
            exercise.setupNotes ?? ""
        } set: { value in
            exercise.setupNotes = value.nilIfBlank
            exercise.specStatus = "setupVerified"
            exercise.specSource = "user"
            exercise.specVerifiedAt = .now
        }
    }

    private func deletePendingSet() {
        guard let set = pendingDeleteSet else { return }
        pendingDeleteSet = nil
        modelContext.delete(set)

        do {
            try modelContext.save()
            deletePulse += 1
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private struct ExerciseSetupEditView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var exercise: Exercise
    let muscle: RoutineMuscleGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(muscle.displayName)
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)

            TextField("Movement name", text: $exercise.name, axis: .vertical)
                .font(HarnessTheme.sessionDetailsFont(30))
                .foregroundStyle(HarnessTheme.textPrimary)

            TextField("Setup notes (optional)", text: optionalBinding(\Exercise.setupNotes), axis: .vertical)
                .font(HarnessTheme.bodyFont(16))
                .foregroundStyle(HarnessTheme.textSecondary)
        }
        .onDisappear {
            exercise.specStatus = "setupVerified"
            exercise.specSource = "user"
            exercise.specVerifiedAt = .now
            modelContext.saveReportingFailure()
        }
    }

    private func optionalBinding(_ keyPath: ReferenceWritableKeyPath<Exercise, String?>) -> Binding<String> {
        Binding(
            get: { exercise[keyPath: keyPath] ?? "" },
            set: { exercise[keyPath: keyPath] = $0.nilIfBlank }
        )
    }
}

private struct WorkoutExerciseSetHistoryRowView: View {
    let row: WorkoutExerciseSetHistoryRow
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(row.sessionTitle)
                    .font(HarnessTheme.bodyFont(15, weight: .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(1)

                Text(row.detailText)
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 4) {
                Text("\(row.workoutSet.reps) x \(WorkoutExerciseFormat.pounds(row.workoutSet.weightLb))")
                    .font(HarnessTheme.bodyFont(15, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(1)

                if let rpe = row.workoutSet.rpe {
                    Text("RPE \(WorkoutExerciseFormat.decimal(rpe))")
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(HarnessTheme.accent)
                    .frame(width: 34, height: 34)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete set \(row.workoutSet.setNumber)")
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

private struct WorkoutExerciseSetHistoryRow: Identifiable {
    let workoutSet: WorkoutSet
    let sessionTitle: String
    let sessionDate: Date
    let exerciseStartedAt: Date?

    var id: UUID { workoutSet.id }

    var detailText: String {
        var parts = [
            WorkoutExerciseFormat.date(sessionDate),
            "set \(workoutSet.setNumber)"
        ]
        if let exerciseStartedAt {
            parts.append("started \(WorkoutExerciseFormat.time(exerciseStartedAt))")
        }
        parts.append("logged \(WorkoutExerciseFormat.time(workoutSet.loggedAt))")
        if let comment = workoutSet.userComment?.trimmingCharacters(in: .whitespacesAndNewlines),
           !comment.isEmpty {
            parts.append(comment)
        }
        return parts.joined(separator: " | ")
    }
}

private enum WorkoutExerciseFormat {
    static func pounds(_ value: Double) -> String {
        "\(decimal(value)) lb"
    }

    static func decimal(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

}

private extension String {
    var normalizedRoutineExerciseName: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct WorkoutPlanRow: View {
    let day: WorkoutRoutineDay

    private var exercises: [WorkoutRoutineExercise] {
        day.exercises.sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text(day.title)
                    .font(HarnessTheme.bodyFont(17, weight: .medium))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(2)

                Text(summaryText)
                    .font(HarnessTheme.captionFont(12, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(day.title), \(exercises.count) exercises")
    }

    private var summaryText: String {
        let names = exercises.map { routineExercise in
            let exerciseName = routineExercise.exercise?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return exerciseName.isEmpty ? routineExercise.plannedName : exerciseName
        }
        guard !names.isEmpty else { return "No exercises yet" }
        return names.prefix(4).joined(separator: ", ")
    }
}

private struct WholeWorkoutRoutineEditView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let routineDays: [WorkoutRoutineDay]

    @State private var instruction = ""
    @State private var draft: WholeWorkoutRoutineDraft?
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var savePulse = 0
    @FocusState private var instructionFocused: Bool

    private var currentDraft: WholeWorkoutRoutineDraft {
        WholeWorkoutRoutineDraft(days: sortedRoutineDays.map { day in
            WholeWorkoutRoutineDayDraft(
                title: day.title,
                exercises: exerciseNames(for: day)
            )
        })
    }

    private var sortedRoutineDays: [WorkoutRoutineDay] {
        routineDays.sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    WholeRoutinePreviewList(title: "Current", draft: currentDraft)

                    if let draft {
                        WholeRoutinePreviewList(title: "Preview", draft: draft)
                    } else {
                        WorkoutPlanEmptyPreview(text: "Apply an edit to preview the full weekly routine before saving.")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)
                .padding(.bottom, 24)
            }

            VStack(spacing: 12) {
                TextEditor(text: $instruction)
                    .font(HarnessTheme.bodyFont(16, weight: .regular))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .focused($instructionFocused)
                    .frame(minHeight: 86, maxHeight: 136)
                    .padding(10)
                    .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        if instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Type a full-routine edit")
                                .font(HarnessTheme.bodyFont(16, weight: .regular))
                                .foregroundStyle(HarnessTheme.textSecondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }

                HStack(spacing: 22) {
                    Spacer(minLength: 0)

                    Button {
                        Task { await proposeEdit() }
                    } label: {
                        Text(isGenerating ? "Editing" : "Apply")
                            .font(HarnessTheme.bodyFont(15, weight: .semibold))
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(canApply ? HarnessTheme.textPrimary : HarnessTheme.textSecondary)
                    .disabled(!canApply)

                    Button {
                        saveDraft()
                    } label: {
                        Text("Save")
                            .font(HarnessTheme.bodyFont(15, weight: .semibold))
                            .frame(width: 92, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(draft == nil ? HarnessTheme.textSecondary : HarnessTheme.textPrimary)
                    .disabled(draft == nil)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .background(.black.opacity(0.94))
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle("Complete routine")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Routine edit", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: savePulse)
    }

    private var canApply: Bool {
        !isGenerating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func exerciseNames(for day: WorkoutRoutineDay) -> [String] {
        day.exercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { exercise in
                let name = exercise.exercise?.name ?? exercise.plannedName
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    private func proposeEdit() async {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isGenerating = true
        do {
            let service = WorkoutPlanEditService()
            draft = try await service.proposeWholeRoutineEdit(
                routine: draft ?? currentDraft,
                instruction: trimmed
            )
            instruction = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isGenerating = false
    }

    private func saveDraft() {
        guard let draft else { return }
        do {
            var exercisesByName = try existingExerciseLookup()
            for day in sortedRoutineDays {
                modelContext.delete(day)
            }
            for (dayIndex, dayDraft) in draft.days.enumerated() {
                let routineDay = WorkoutRoutineDay(title: dayDraft.title, sortOrder: dayIndex)
                modelContext.insert(routineDay)
                for (exerciseIndex, name) in dayDraft.exercises.enumerated() {
                    let exercise = resolveExercise(named: name, in: &exercisesByName)
                    modelContext.insert(WorkoutRoutineExercise(
                        routineDay: routineDay,
                        exercise: exercise,
                        sortOrder: exerciseIndex,
                        plannedName: exercise.name
                    ))
                }
            }
            try modelContext.save()
            savePulse += 1
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func existingExerciseLookup() throws -> [String: Exercise] {
        let descriptor = FetchDescriptor<Exercise>()
        let exercises = try modelContext.fetch(descriptor)
        var lookup: [String: Exercise] = [:]
        for exercise in exercises {
            let key = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lookup[key] == nil {
                lookup[key] = exercise
            }
        }
        return lookup
    }

    private func resolveExercise(named rawName: String, in lookup: inout [String: Exercise]) -> Exercise {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()
        if let existing = lookup[normalized] {
            return existing
        }

        let exercise = Exercise(name: trimmed.isEmpty ? "Exercise" : trimmed)
        modelContext.insert(exercise)
        lookup[normalized] = exercise
        return exercise
    }
}

private struct WorkoutPlanEditView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let routineDay: WorkoutRoutineDay

    @State private var instruction = ""
    @State private var draft: WorkoutPlanEditDraft?
    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var savePulse = 0
    @FocusState private var instructionFocused: Bool

    private var currentExerciseNames: [String] {
        routineDay.exercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .map { exercise in
                let name = exercise.exercise?.name ?? exercise.plannedName
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    WorkoutPlanExerciseList(
                        title: "Current",
                        subtitle: routineDay.title,
                        exercises: currentExerciseNames
                    )

                    if let draft {
                        WorkoutPlanExerciseList(
                            title: "Preview",
                            subtitle: draft.title,
                            exercises: draft.exercises
                        )
                    } else {
                        WorkoutPlanEmptyPreview()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 26)
                .padding(.bottom, 24)
            }

            VStack(spacing: 12) {
                TextEditor(text: $instruction)
                    .font(HarnessTheme.bodyFont(16, weight: .regular))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .focused($instructionFocused)
                    .frame(minHeight: 86, maxHeight: 136)
                    .padding(10)
                    .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        if instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Type an edit")
                                .font(HarnessTheme.bodyFont(16, weight: .regular))
                                .foregroundStyle(HarnessTheme.textSecondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 18)
                                .allowsHitTesting(false)
                        }
                    }

                HStack(spacing: 22) {
                    Spacer(minLength: 0)

                    Button {
                        Task { await proposeEdit() }
                    } label: {
                        Text(isGenerating ? "Editing" : "Apply")
                            .font(HarnessTheme.bodyFont(15, weight: .semibold))
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(canApply ? HarnessTheme.textPrimary : HarnessTheme.textSecondary)
                    .disabled(!canApply)

                    Button {
                        saveDraft()
                    } label: {
                        Text("Save")
                            .font(HarnessTheme.bodyFont(15, weight: .semibold))
                            .frame(width: 92, height: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(draft == nil ? HarnessTheme.textSecondary : HarnessTheme.textPrimary)
                    .disabled(draft == nil)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 18)
            .background(.black.opacity(0.94))
        }
        .background(HarnessTheme.background.ignoresSafeArea())
        .navigationTitle(routineDay.title)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Plan edit", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: savePulse)
    }

    private var canApply: Bool {
        !isGenerating && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func proposeEdit() async {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isGenerating = true
        do {
            let service = WorkoutPlanEditService()
            draft = try await service.proposeEdit(
                title: draft?.title ?? routineDay.title,
                exercises: draft?.exercises ?? currentExerciseNames,
                instruction: trimmed
            )
            instruction = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isGenerating = false
    }

    private func saveDraft() {
        guard let draft else { return }
        do {
            var exercisesByName = try existingExerciseLookup()
            routineDay.title = draft.title
            routineDay.updatedAt = .now
            for exercise in routineDay.exercises {
                modelContext.delete(exercise)
            }
            routineDay.exercises.removeAll()
            for (index, name) in draft.exercises.enumerated() {
                let exercise = resolveExercise(named: name, in: &exercisesByName)
                modelContext.insert(WorkoutRoutineExercise(
                    routineDay: routineDay,
                    exercise: exercise,
                    sortOrder: index,
                    plannedName: exercise.name
                ))
            }
            try modelContext.save()
            savePulse += 1
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func existingExerciseLookup() throws -> [String: Exercise] {
        let descriptor = FetchDescriptor<Exercise>()
        let exercises = try modelContext.fetch(descriptor)
        var lookup: [String: Exercise] = [:]
        for exercise in exercises {
            let key = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lookup[key] == nil {
                lookup[key] = exercise
            }
        }
        return lookup
    }

    private func resolveExercise(named rawName: String, in lookup: inout [String: Exercise]) -> Exercise {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.lowercased()
        if let existing = lookup[normalized] {
            return existing
        }

        let exercise = Exercise(name: trimmed.isEmpty ? "Exercise" : trimmed)
        modelContext.insert(exercise)
        lookup[normalized] = exercise
        return exercise
    }
}

private struct WorkoutPlanExerciseList: View {
    let title: String
    let subtitle: String
    let exercises: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(HarnessTheme.captionFont(12, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary.opacity(0.82))

            Text(subtitle)
                .font(HarnessTheme.bodyFont(19, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(numberedExercises) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(item.number).")
                            .font(HarnessTheme.bodyFont(14, weight: .regular))
                            .foregroundStyle(HarnessTheme.textSecondary.opacity(0.70))
                            .frame(width: 24, alignment: .trailing)

                        Text(item.name)
                            .font(HarnessTheme.bodyFont(16, weight: .regular))
                            .foregroundStyle(HarnessTheme.textPrimary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private var numberedExercises: [NumberedWorkoutExercise] {
        exercises.enumerated().map {
            NumberedWorkoutExercise(number: $0.offset + 1, name: $0.element)
        }
    }
}

private struct WholeRoutinePreviewList: View {
    let title: String
    let draft: WholeWorkoutRoutineDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(HarnessTheme.captionFont(12, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary.opacity(0.82))

            VStack(alignment: .leading, spacing: 22) {
                ForEach(draft.days) { day in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(day.title)
                            .font(HarnessTheme.bodyFont(18, weight: .medium))
                            .foregroundStyle(HarnessTheme.textPrimary)
                            .lineLimit(2)

                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(day.numberedExercises) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(item.number).")
                                        .font(HarnessTheme.bodyFont(14, weight: .regular))
                                        .foregroundStyle(HarnessTheme.textSecondary.opacity(0.70))
                                        .frame(width: 24, alignment: .trailing)

                                    Text(item.name)
                                        .font(HarnessTheme.bodyFont(15, weight: .regular))
                                        .foregroundStyle(HarnessTheme.textPrimary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}

private struct WorkoutPlanEmptyPreview: View {
    let text: String

    init(text: String = "Apply an edit to see the revised plan before saving.") {
        self.text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preview")
                .font(HarnessTheme.captionFont(12, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary.opacity(0.82))
            Text(text)
                .font(HarnessTheme.bodyFont(15, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary)
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WorkoutPlanEditDraft: Codable, Equatable {
    let title: String
    let exercises: [String]
}

private struct WholeWorkoutRoutineDraft: Codable, Equatable {
    let days: [WholeWorkoutRoutineDayDraft]
}

private struct WholeWorkoutRoutineDayDraft: Codable, Equatable, Identifiable {
    let title: String
    let exercises: [String]

    var id: String {
        ([title] + exercises).joined(separator: "|")
    }

    var numberedExercises: [NumberedWorkoutExercise] {
        exercises.enumerated().map {
            NumberedWorkoutExercise(number: $0.offset + 1, name: $0.element)
        }
    }
}

private struct NumberedWorkoutExercise: Identifiable, Equatable {
    let number: Int
    let name: String

    var id: String {
        "\(number)|\(name)"
    }
}

@MainActor
private struct WorkoutPlanEditService {
    func proposeEdit(
        title: String,
        exercises: [String],
        instruction: String
    ) async throws -> WorkoutPlanEditDraft {
        let client = HarnessBackendChatClient()
        let response = try await client.streamPlainReply(
            userText: userPrompt(title: title, exercises: exercises, instruction: instruction),
            system: systemPrompt
        )
        return try Self.parseDraft(from: response, fallbackTitle: title)
    }

    func proposeCustomWorkout(instruction: String) async throws -> WorkoutPlanEditDraft {
        let client = HarnessBackendChatClient()
        let response = try await client.streamPlainReply(
            userText: "Create a one-off workout for today from this request: \(instruction)",
            system: customWorkoutSystemPrompt
        )
        return try Self.parseDraft(from: response, fallbackTitle: "Custom Workout")
    }

    func proposeWholeRoutineEdit(
        routine: WholeWorkoutRoutineDraft,
        instruction: String
    ) async throws -> WholeWorkoutRoutineDraft {
        let client = HarnessBackendChatClient()
        let response = try await client.streamPlainReply(
            userText: wholeRoutineUserPrompt(routine: routine, instruction: instruction),
            system: wholeRoutineSystemPrompt
        )
        return try Self.parseWholeRoutineDraft(from: response)
    }

    private var systemPrompt: String {
        """
        You edit one workout routine day. Return JSON only, with no markdown and no prose.
        Schema: {"title":"Plan title","exercises":["Exercise name"]}
        Preserve exercise names unless the user clearly asks to rename, replace, add, remove, or reorder them.
        Keep the plan practical for a gym workout. Do not include sets, reps, weights, comments, IDs, or explanations.
        If the user asks for a vague change, make the smallest reasonable edit.
        """
    }

    private var customWorkoutSystemPrompt: String {
        """
        You draft one custom workout for today. Return JSON only, with no markdown and no prose.
        Schema: {"title":"Workout title","exercises":["Exercise name"]}
        Respect constraints like time available, equipment, fatigue, injuries, muscle groups, or exclusions.
        Keep it practical and short when the user is time-constrained. Use common exercise names.
        Do not include sets, reps, weights, comments, IDs, or explanations.
        """
    }

    private var wholeRoutineSystemPrompt: String {
        """
        You edit a weekly workout routine made of multiple workout days. Return JSON only, with no markdown and no prose.
        Schema: {"days":[{"title":"Day title","exercises":["Exercise name"]}]}
        You may reorder days, rename days, move exercises between days, add exercises, remove exercises, replace exercises, or reorder exercises when the user asks.
        Preserve existing day titles and exercise names unless the user clearly asks to change them.
        Keep every day practical for a gym workout. Do not include sets, reps, weights, comments, IDs, or explanations.
        If the user asks for a vague change, make the smallest reasonable edit.
        """
    }

    private func userPrompt(title: String, exercises: [String], instruction: String) -> String {
        """
        Current title: \(title)
        Current exercises:
        \(exercises.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))

        Edit request: \(instruction)
        """
    }

    private func wholeRoutineUserPrompt(routine: WholeWorkoutRoutineDraft, instruction: String) -> String {
        let daysText = routine.days.enumerated().map { dayIndex, day in
            let exercises = day.exercises.enumerated().map { exerciseIndex, exercise in
                "\(exerciseIndex + 1). \(exercise)"
            }.joined(separator: "\n")
            return "Day \(dayIndex + 1): \(day.title)\n\(exercises)"
        }.joined(separator: "\n\n")

        return """
        Current routine:
        \(daysText)

        Edit request: \(instruction)
        """
    }

    private static func parseDraft(from response: String, fallbackTitle: String) throws -> WorkoutPlanEditDraft {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonText = extractJSONObject(from: trimmed) ?? trimmed
        guard let data = jsonText.data(using: .utf8) else {
            throw HarnessAssistantError.assistantReplyFailed("Could not read the proposed plan.")
        }

        let decoded = try JSONDecoder().decode(WorkoutPlanEditDraft.self, from: data)
        let title = String(decoded.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        let exercises = decoded.exercises
            .prefix(30)
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)) }
            .filter { !$0.isEmpty }

        guard !exercises.isEmpty else {
            throw HarnessAssistantError.assistantReplyFailed("The proposed plan had no exercises.")
        }

        return WorkoutPlanEditDraft(
            title: title.isEmpty ? fallbackTitle : title,
            exercises: exercises
        )
    }

    private static func parseWholeRoutineDraft(from response: String) throws -> WholeWorkoutRoutineDraft {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonText = extractJSONObject(from: trimmed) ?? trimmed
        guard let data = jsonText.data(using: .utf8) else {
            throw HarnessAssistantError.assistantReplyFailed("Could not read the proposed routine.")
        }

        let decoded = try JSONDecoder().decode(WholeWorkoutRoutineDraft.self, from: data)
        let days = decoded.days.prefix(14).compactMap { day -> WholeWorkoutRoutineDayDraft? in
            let title = String(day.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            let exercises = day.exercises
                .prefix(30)
                .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)) }
                .filter { !$0.isEmpty }
            guard !title.isEmpty, !exercises.isEmpty else { return nil }
            return WholeWorkoutRoutineDayDraft(title: title, exercises: exercises)
        }

        guard !days.isEmpty else {
            throw HarnessAssistantError.assistantReplyFailed("The proposed routine had no workout days.")
        }

        return WholeWorkoutRoutineDraft(days: days)
    }

    private static func extractJSONObject(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start <= end else {
            return nil
        }
        return String(text[start ... end])
    }
}

private enum ExerciseProgressDirection: Equatable {
    case first
    case up
    case down
    case flat

    var accessibilityText: String {
        switch self {
        case .first:
            return "first logged workout"
        case .up:
            return "progress up"
        case .down:
            return "progress down"
        case .flat:
            return "progress unchanged"
        }
    }

    var displayText: String {
        switch self {
        case .first:
            return "First"
        case .up:
            return "Up"
        case .down:
            return "Down"
        case .flat:
            return "Same"
        }
    }
}

private struct CompletedExerciseProgress: Identifiable, Equatable {
    let id: UUID
    let name: String
    let direction: ExerciseProgressDirection
}

private struct CompletedSessionSummary: Identifiable, Equatable {
    let id: UUID
    let title: String
    let durationText: String
    let exerciseCount: Int
    let setCount: Int
    let exerciseProgress: [CompletedExerciseProgress]

    @MainActor
    init(session: WorkoutSession, endedAt: Date, modelContainer: ModelContainer) {
        self.id = session.id
        self.title = session.displayTitle
        self.durationText = Self.formatDuration(from: session.startedAt, to: endedAt)
        self.exerciseCount = session.sessionExercises.filter { !$0.sets.isEmpty }.count
        self.setCount = session.sessionExercises.reduce(0) { total, exercise in
            total + exercise.sets.count
        }
        let completed = Self.completedSessions(excluding: session, modelContainer: modelContainer)
        self.exerciseProgress = Self.exerciseProgress(for: session, completedSessions: completed)
    }

    private static func formatDuration(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(max(1, minutes))m"
    }

    @MainActor
    private static func completedSessions(
        excluding session: WorkoutSession,
        modelContainer: ModelContainer
    ) -> [WorkoutSession] {
        let context = ModelContext(modelContainer)
        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.status == "completed" },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 30
        return context.fetchReportingFailure(descriptor).filter { $0.id != session.id }
    }

    private static func exerciseProgress(
        for session: WorkoutSession,
        completedSessions: [WorkoutSession]
    ) -> [CompletedExerciseProgress] {
        session.sessionExercises
            .sorted { $0.sortOrder < $1.sortOrder }
            .filter { !$0.sets.isEmpty }
            .map { exercise in
                let previous = previousMatch(for: exercise, in: completedSessions)
                return CompletedExerciseProgress(
                    id: exercise.id,
                    name: exercise.exercise?.name ?? "Exercise",
                    direction: progressDirection(current: exercise, previous: previous)
                )
            }
    }

    private static func previousMatch(
        for exercise: SessionExercise,
        in sessions: [WorkoutSession]
    ) -> SessionExercise? {
        let currentID = exercise.exercise?.id
        let currentName = normalizedName(exercise.exercise?.name)

        for session in sessions {
            if let match = session.sessionExercises.first(where: { candidate in
                guard !candidate.sets.isEmpty else { return false }
                if let currentID, candidate.exercise?.id == currentID {
                    return true
                }
                return normalizedName(candidate.exercise?.name) == currentName
            }) {
                return match
            }
        }

        return nil
    }

    private static func progressDirection(
        current: SessionExercise,
        previous: SessionExercise?
    ) -> ExerciseProgressDirection {
        guard let previous, !previous.sets.isEmpty else { return .first }
        let currentLoad = current.sets.map(\.weightLb).max() ?? 0
        let previousLoad = previous.sets.map(\.weightLb).max() ?? 0
        if currentLoad > previousLoad + 0.01 {
            return .up
        }
        if currentLoad < previousLoad - 0.01 {
            return .down
        }
        return .flat
    }

    private static func normalizedName(_ name: String?) -> String {
        name?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }
}

private struct CompletedSessionGate: View {
    let summary: CompletedSessionSummary
    let onResume: () -> Void
    let onExit: () -> Void

    fileprivate static let successGreen = Color(red: 0.25, green: 0.95, blue: 0.52)

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.title)
                        .font(HarnessTheme.editorialHeadingFont(40))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .accessibilityAddTraits(.isHeader)

                    Text(metadataText)
                        .font(HarnessTheme.captionFont(12, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }

                VStack(spacing: 0) {
                    ForEach(summary.exerciseProgress) { exercise in
                        CompletedExerciseProgressRow(
                            progress: exercise,
                            showsDivider: exercise.id != summary.exerciseProgress.last?.id
                        )
                    }
                }

                VStack(spacing: 14) {
                    Button(action: onExit) {
                        Text("Done")
                            .font(HarnessTheme.bodyFont(16, weight: .semibold))
                            .foregroundStyle(HarnessTheme.background.opacity(0.94))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(HarnessTheme.textPrimary, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Done")

                    Button("Resume workout", action: onResume)
                        .font(HarnessTheme.captionFont(12, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 430)
            .padding(.horizontal, 24)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .harnessScreen()
    }

    private var metadataText: String {
        let exercises = "\(summary.exerciseCount) \(summary.exerciseCount == 1 ? "exercise" : "exercises")"
        let sets = "\(summary.setCount) \(summary.setCount == 1 ? "set" : "sets")"
        return "\(summary.durationText) · \(exercises) · \(sets)"
    }
}

private struct CompletedExerciseProgressRow: View {
    let progress: CompletedExerciseProgress
    let showsDivider: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(progress.name)
                    .font(HarnessTheme.bodyFont(16, weight: .medium))
                    .foregroundStyle(HarnessTheme.textPrimary.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Spacer(minLength: 12)

                Text(progress.direction.displayText)
                    .font(HarnessTheme.captionFont(12, weight: .semibold))
                    .foregroundStyle(directionColor)
            }
            .frame(minHeight: 44)

            Divider()
                .overlay(HarnessTheme.divider)
                .opacity(showsDivider ? 1 : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(progress.name), \(progress.direction.accessibilityText)")
    }

    private var directionColor: Color {
        switch progress.direction {
        case .first:
            return HarnessTheme.textSecondary
        case .up:
            return CompletedSessionGate.successGreen
        case .down:
            return HarnessTheme.accent
        case .flat:
            return HarnessTheme.textSecondary
        }
    }
}

private struct HomeLogoutButton: View {
    let isLoggingOut: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoggingOut {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 15, weight: .semibold))
                }

                Text("Log out")
                    .font(HarnessTheme.bodyFont(15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(HarnessTheme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLoggingOut)
        .background(.black.opacity(0.34), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .glassEffect(.regular.interactive(), in: Capsule())
        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
        .accessibilityLabel(isLoggingOut ? "Logging out" : "Log out")
    }
}

#Preview {
    let coordinator = HarnessAppCoordinator.previewReady()
    AssistantHomeView()
        .environment(coordinator)
        .environment(coordinator.auth)
        .modelContainer(try! HarnessModelContainer.make(inMemory: true))
}

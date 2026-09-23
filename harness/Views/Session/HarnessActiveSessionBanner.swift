import Observation
import SwiftData
import SwiftUI
import UIKit

struct HarnessActiveSessionBanner: View {
    let session: WorkoutSession
    let plan: WorkoutSessionPlan
    @Bindable var controlsState: HarnessWorkoutControlsState
    let onStop: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editedExerciseID: UUID?
    @State private var acceptedSetCount = 0
    @State private var selectedExerciseID: UUID?
    @State private var isShowingAddExercise = false
    @State private var isShowingExerciseHistory = false
    @State private var persistenceError: String?
    @FocusState private var focusedSetInput: WorkoutSetInputField?

    fileprivate static let activeGreen = Color(red: 0.31, green: 0.96, blue: 0.55)
    fileprivate static let activeGreenText = Color(red: 0.62, green: 1.0, blue: 0.72)
    private static let activeRed = Color(red: 1.0, green: 0.23, blue: 0.22)
    private static let activeRedText = Color(red: 1.0, green: 0.68, blue: 0.64)

    private var exercises: [SessionExercise] {
        session.sessionExercises.sorted { lhs, rhs in
            if lhs.sortOrder == rhs.sortOrder {
                let lhsDate = lhs.startedAt ?? session.startedAt
                let rhsDate = rhs.startedAt ?? session.startedAt
                return lhsDate < rhsDate
            }
            return lhs.sortOrder < rhs.sortOrder
        }
    }

    private var currentExercise: SessionExercise? {
        if let selected = exercises.first(where: { $0.id == selectedExerciseID }) {
            return selected
        }
        return exercises
            .filter { $0.startedAt != nil || !$0.sets.isEmpty }
            .max { activityDate(for: $0) < activityDate(for: $1) }
            ?? exercises.first
    }

    private var loggedSets: [WorkoutSet] {
        currentExercise?.sets.sorted { lhs, rhs in
            if lhs.setNumber == rhs.setNumber {
                return lhs.loggedAt < rhs.loggedAt
            }
            return lhs.setNumber < rhs.setNumber
        } ?? []
    }

    private var nextSetNumber: Int {
        loggedSets.count + 1
    }

    private var canAcceptSet: Bool {
        parsedDraft.reps != nil && parsedDraft.weight != nil
    }

    private var workoutProgressText: String {
        guard !exercises.isEmpty else { return session.displayTitle }
        return "\(session.displayTitle) · \(exercises.count) exercises"
    }

    private var primaryExerciseTitle: String {
        if let currentExercise {
            return currentExercise.exercise?.name ?? "Exercise"
        }
        return "Choose an exercise"
    }

    var body: some View {
        bottomDockedContent
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86), value: currentExercise?.id)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.9), value: loggedSets.count)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        .onAppear {
            selectedExerciseID = currentExercise?.id
            resetDraftForCurrentExerciseIfNeeded()
        }
        .onChange(of: currentExercise?.id) {
            resetDraftForCurrentExercise()
            syncLiveActivity()
        }
        .sheet(isPresented: $isShowingAddExercise) {
            ExercisePickerSheet(
                onSelect: addExercise
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
            .presentationBackground(HarnessTheme.background)
        }
        .sheet(isPresented: $isShowingExerciseHistory) {
            if let currentExercise {
                WorkoutExerciseHistorySheet(
                    currentExercise: currentExercise
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(24)
                .presentationBackground(HarnessTheme.background)
            }
        }
        .sensoryFeedback(.success, trigger: acceptedSetCount)
        .alert("Workout data", isPresented: Binding(
            get: { persistenceError != nil },
            set: { if !$0 { persistenceError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(persistenceError ?? "")
        }
    }

    private var bottomDockedContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            bottomContextRow

            VStack(alignment: .leading, spacing: 16) {
                bottomExerciseHeader
                workoutControlState
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .simultaneousGesture(exerciseSwipeGesture)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottomExerciseHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            if currentExercise != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(primaryExerciseTitle)
                        .font(HarnessTheme.sessionDetailsFont(34))
                        .foregroundStyle(HarnessTheme.textPrimary.opacity(0.94))
                        .lineLimit(2)
                        .minimumScaleFactor(0.72)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 0)

                    Button {
                        isShowingExerciseHistory = true
                    } label: {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(HarnessTheme.textSecondary.opacity(0.72))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show history for \(primaryExerciseTitle)")
                }
            } else {
                Text(primaryExerciseTitle)
                    .font(HarnessTheme.sessionDetailsFont(34))
                    .foregroundStyle(HarnessTheme.textPrimary.opacity(0.94))
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .accessibilityAddTraits(.isHeader)
            }

            HStack(spacing: 8) {
                if exercises.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(exercises) { exercise in
                            Circle()
                                .fill(exercise.id == currentExercise?.id ? HarnessTheme.textPrimary : HarnessTheme.textSecondary.opacity(0.35))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Exercise \((exercises.firstIndex { $0.id == currentExercise?.id } ?? 0) + 1) of \(exercises.count)")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment:
                            selectAdjacentExercise(offset: 1)
                        case .decrement:
                            selectAdjacentExercise(offset: -1)
                        @unknown default:
                            break
                        }
                    }
                }

                Button {
                    isShowingAddExercise = true
                } label: {
                    Label("New exercise", systemImage: "plus")
                        .font(HarnessTheme.captionFont(11, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choose an existing exercise or create a new one")
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottomContextRow: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(workoutProgressText)
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)

            Spacer(minLength: 0)

            timerPill
        }
    }

    @ViewBuilder
    private var workoutControlState: some View {
        if let currentExercise {
            activeExerciseControls(currentExercise)
        } else {
            Button("Add exercise", systemImage: "plus") {
                isShowingAddExercise = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var timerPill: some View {
        Button(action: onStop) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Self.activeRed)
                    .frame(width: 7, height: 7)
                    .shadow(color: Self.activeRed.opacity(0.45), radius: 8)

                TimelineView(.periodic(from: session.startedAt, by: 1)) { timeline in
                    Text(HarnessWorkoutElapsedTime.format(since: session.startedAt, now: timeline.date))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Self.activeRedText)
                        .lineLimit(1)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Self.activeRed.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End session")
        .accessibilityHint("Stops the active workout")
    }

    private func activeExerciseControls(_ sessionExercise: SessionExercise) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !loggedSets.isEmpty {
                VStack(spacing: 6) {
                    ForEach(loggedSets) { set in
                        LoggedWorkoutSetRow(
                            set: set,
                            focusedInput: $focusedSetInput
                        )
                        .transition(
                            .move(edge: .top)
                                .combined(with: .opacity)
                        )
                    }
                }
            }

            nextSetInput
        }
    }

    private var nextSetInput: some View {
        HStack(spacing: 8) {
            WorkoutSetNumberField(
                title: "Reps",
                text: $controlsState.draftReps,
                keyboardType: .numberPad,
                focusedInput: $focusedSetInput,
                field: .reps
            )
            .frame(maxWidth: .infinity)

            WorkoutSetNumberField(
                title: "Lb",
                text: $controlsState.draftWeight,
                keyboardType: .decimalPad,
                focusedInput: $focusedSetInput,
                field: .weight
            )
            .frame(maxWidth: .infinity)

            Button(action: acceptSet) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(HarnessTheme.background)
                    .frame(width: 38, height: 38)
                    .background(canAcceptSet ? HarnessTheme.textPrimary : HarnessTheme.textPrimary.opacity(0.42), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canAcceptSet)
            .accessibilityLabel("Add set \(nextSetNumber)")
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedSetInput = nil
                }
            }
        }
    }

    private var parsedDraft: (reps: Int?, weight: Double?) {
        let reps = Int(controlsState.draftReps.trimmingCharacters(in: .whitespacesAndNewlines))
        let weight = Double(controlsState.draftWeight.trimmingCharacters(in: .whitespacesAndNewlines))
        return (
            reps.flatMap { $0 > 0 ? $0 : nil },
            weight.flatMap { $0 >= 0 ? $0 : nil }
        )
    }

    private func acceptSet() {
        guard let sessionExercise = currentExercise else { return }
        let parsed = parsedDraft
        guard let reps = parsed.reps, let weight = parsed.weight else { return }

        let record = WorkoutSet(
            sessionExercise: sessionExercise,
            setNumber: nextSetNumber,
            reps: reps,
            weightLb: weight
        )
        sessionExercise.startedAt = sessionExercise.startedAt ?? .now
        sessionExercise.completedAt = nil
        modelContext.insert(record)
        sessionExercise.sets.append(record)
        guard saveChanges() else { return }

        acceptedSetCount += 1
        resetDraftValues(for: sessionExercise, loggedSetCount: record.setNumber)
    }

    private func addExercise(_ exercise: Exercise) {
        let sessionExercise = SessionExercise(
            session: session,
            exercise: exercise,
            sortOrder: (exercises.map(\.sortOrder).max() ?? -1) + 1
        )
        modelContext.insert(sessionExercise)
        session.sessionExercises.append(sessionExercise)
        guard saveChanges() else { return }
        activateExercise(sessionExercise)
    }

    private func activateExercise(_ sessionExercise: SessionExercise) {
        guard sessionExercise.id != currentExercise?.id else { return }
        if sessionExercise.startedAt == nil {
            sessionExercise.startedAt = .now
            guard saveChanges() else { return }
        }
        selectedExerciseID = sessionExercise.id
        resetDraftValues(for: sessionExercise, loggedSetCount: sessionExercise.sets.count)
    }

    private func selectAdjacentExercise(offset: Int) {
        guard let currentExercise,
              let index = exercises.firstIndex(where: { $0.id == currentExercise.id }) else { return }
        let nextIndex = index + offset
        guard exercises.indices.contains(nextIndex) else { return }
        activateExercise(exercises[nextIndex])
    }

    private var exerciseSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard abs(value.translation.width) >= 56,
                      abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                focusedSetInput = nil
                selectAdjacentExercise(offset: value.translation.width < 0 ? 1 : -1)
            }
    }

    private func saveChanges() -> Bool {
        do {
            try modelContext.save()
            syncLiveActivity()
            return true
        } catch {
            modelContext.rollback()
            persistenceError = "Your change was not saved. Nothing was deleted. \(error.localizedDescription)"
            return false
        }
    }

    private func resetDraftForCurrentExerciseIfNeeded() {
        guard editedExerciseID != currentExercise?.id else { return }
        resetDraftForCurrentExercise()
    }

    private func resetDraftForCurrentExercise() {
        editedExerciseID = currentExercise?.id
        guard let currentExercise else {
            controlsState.resetDraft(reps: nil, weightLb: nil)
            return
        }
        resetDraftValues(for: currentExercise, loggedSetCount: loggedSets.count)
    }

    private func resetDraftValues(for sessionExercise: SessionExercise, loggedSetCount: Int) {
        let target = targetForNextSet(sessionExercise: sessionExercise, loggedSetCount: loggedSetCount)
        controlsState.resetDraft(reps: target.reps, weightLb: target.weightLb)
    }

    private func targetForNextSet(sessionExercise: SessionExercise, loggedSetCount: Int) -> WorkoutSetTarget {
        let plannedTargets = plannedTargets(for: sessionExercise)
        let plannedExercise = plannedExercise(for: sessionExercise)

        if plannedTargets.indices.contains(loggedSetCount) {
            return plannedTargets[loggedSetCount]
        }

        if let last = sessionExercise.sets.sorted(by: { $0.setNumber < $1.setNumber }).last {
            return WorkoutSetTarget(reps: last.reps, weightLb: last.weightLb)
        }

        if let first = plannedTargets.first {
            return first
        }

        return WorkoutSetTarget(reps: plannedExercise?.repRange.upperBound ?? 10, weightLb: 0)
    }

    private func plannedTargets(for sessionExercise: SessionExercise) -> [WorkoutSetTarget] {
        plannedExercise(for: sessionExercise)?.sets ?? []
    }

    private func plannedExercise(for sessionExercise: SessionExercise) -> WorkoutExercisePlan? {
        let exerciseName = sessionExercise.exercise?.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return plan.exercises.first { planned in
            if planned.exerciseId == sessionExercise.exercise?.id {
                return true
            }
            return planned.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == exerciseName
        }
    }

    private func formatPounds(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }

    private func normalizedName(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }

    private func activityDate(for exercise: SessionExercise) -> Date {
        exercise.sets.map(\.loggedAt).max() ?? exercise.startedAt ?? session.startedAt
    }

    private func syncLiveActivity() {
        HarnessWorkoutLiveActivityManager.sync(
            activeSession: session,
            currentExerciseID: currentExercise?.id
        )
    }
}

private struct SessionExerciseListSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let session: WorkoutSession
    let currentExerciseID: UUID?
    let onSelect: (SessionExercise) -> Void
    @State private var isAddingExercise = false
    @State private var pendingDelete: SessionExercise?

    private var exercises: [SessionExercise] {
        session.sessionExercises.sorted { $0.sortOrder < $1.sortOrder }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(exercises) { sessionExercise in
                    HStack(spacing: 12) {
                        Button {
                            onSelect(sessionExercise)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(sessionExercise.exercise?.name ?? "Exercise")
                                    .foregroundStyle(HarnessTheme.textPrimary)
                                Text("\(sessionExercise.sets.count) \(sessionExercise.sets.count == 1 ? "set" : "sets")")
                                    .font(.caption)
                                    .foregroundStyle(HarnessTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        if sessionExercise.id == currentExerciseID {
                            Text("Current")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(HarnessActiveSessionBanner.activeGreenText)
                        }

                        Button(role: .destructive) {
                            pendingDelete = sessionExercise
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(sessionExercise.exercise?.name ?? "exercise")")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HarnessTheme.background)
            .navigationTitle("Exercises")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add", systemImage: "plus") { isAddingExercise = true }
                }
            }
        }
        .sheet(isPresented: $isAddingExercise) {
            ExercisePickerSheet(
                onSelect: addExercise
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
            .presentationBackground(HarnessTheme.background)
        }
        .confirmationDialog(
            "Delete this exercise?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete exercise", role: .destructive, action: deleteExercise)
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private func addExercise(_ exercise: Exercise) {
        let sessionExercise = SessionExercise(
            session: session,
            exercise: exercise,
            sortOrder: (exercises.map(\.sortOrder).max() ?? -1) + 1
        )
        modelContext.insert(sessionExercise)
        session.sessionExercises.append(sessionExercise)
        guard modelContext.saveReportingFailure() else { return }
        HarnessWorkoutLiveActivityManager.sync(activeSession: session)
        onSelect(sessionExercise)
        isAddingExercise = false
        dismiss()
    }

    private func deleteExercise() {
        guard let pendingDelete else { return }
        modelContext.delete(pendingDelete)
        if modelContext.saveReportingFailure() {
            HarnessWorkoutLiveActivityManager.sync(activeSession: session)
        }
        self.pendingDelete = nil
    }
}

private struct LoggedWorkoutSetRow: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var set: WorkoutSet
    @FocusState.Binding var focusedInput: WorkoutSetInputField?

    var body: some View {
        HStack(spacing: 8) {
            TextField("Reps", value: $set.reps, format: .number)
                .focused($focusedInput, equals: .loggedReps(set.id))
                .keyboardType(.numberPad)
                .textFieldStyle(.plain)
                .font(HarnessTheme.bodyFont(15, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)
                .lineLimit(1)
                .monospacedDigit()
                .frame(width: 70)
                .accessibilityLabel("Set \(set.setNumber) reps")

            Text("x")
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .frame(maxWidth: .infinity)

            TextField("Weight", value: $set.weightLb, format: .number.precision(.fractionLength(0...1)))
                .focused($focusedInput, equals: .loggedWeight(set.id))
                .keyboardType(.decimalPad)
                .textFieldStyle(.plain)
                .font(HarnessTheme.bodyFont(15, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)
                .lineLimit(1)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
                .accessibilityLabel("Set \(set.setNumber) weight in pounds")

            Button(role: .destructive, action: deleteSet) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(HarnessTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete set \(set.setNumber)")
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(HarnessTheme.background.opacity(0.42), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onChange(of: set.reps) { _, reps in
            set.reps = max(1, reps)
            saveAndSync()
        }
        .onChange(of: set.weightLb) { _, weight in
            set.weightLb = max(0, weight)
            saveAndSync()
        }
    }

    private func deleteSet() {
        let session = set.sessionExercise?.session
        let remaining = set.sessionExercise?.sets
            .filter { $0.id != set.id }
            .sorted { $0.setNumber < $1.setNumber } ?? []
        modelContext.delete(set)
        for (index, item) in remaining.enumerated() {
            item.setNumber = index + 1
        }
        saveAndSync(session: session)
    }

    private func saveAndSync(session: WorkoutSession? = nil) {
        guard modelContext.saveReportingFailure(),
              let session = session ?? set.sessionExercise?.session else { return }
        HarnessWorkoutLiveActivityManager.sync(activeSession: session)
    }
}

private struct ExercisePickerSheet: View {
    let onSelect: (Exercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Exercise.name) private var exerciseCatalog: [Exercise]
    @State private var searchText = ""
    @State private var errorMessage: String?

    private var newExerciseName: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreateExercise: Bool {
        !newExerciseName.isEmpty
    }

    private var visibleExercises: [Exercise] {
        let query = normalized(searchText)
        return exerciseCatalog.filter { exercise in
            guard !query.isEmpty else { return true }
            return normalized(exercise.name).contains(query)
                || normalized(exercise.equipment).contains(query)
                || normalized(exercise.implement).contains(query)
        }
    }

    var body: some View {
        let exercises = visibleExercises

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if exercises.isEmpty && !canCreateExercise {
                        emptyState
                    } else {
                        LazyVStack(spacing: 0) {
                            if canCreateExercise {
                                createExerciseRow

                                if !exercises.isEmpty {
                                    Divider()
                                        .overlay(.white.opacity(0.08))
                                        .padding(.leading, 14)
                                }
                            }

                            ForEach(exercises) { exercise in
                                exerciseListRow(exercise, isLast: exercise.id == exercises.last?.id)
                            }
                        }
                        .background(
                            HarnessTheme.surface.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(.white.opacity(0.08), lineWidth: 1)
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 30)
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
            .scrollIndicators(.hidden)
            .scrollContentBackground(.hidden)
            .background(HarnessTheme.background.ignoresSafeArea())
            .alert(
                "Exercise setup",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Add exercise")
                .font(HarnessTheme.sessionDetailsFont(30))
                .foregroundStyle(HarnessTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Text("Choose any exercise to add to this workout.")
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No exercises found")
                .font(HarnessTheme.bodyFont(18, weight: .semibold))
                .foregroundStyle(HarnessTheme.textPrimary)

            Text(searchText.isEmpty ? "Search by name to find or create one." : "Try a shorter search.")
                .font(HarnessTheme.bodyFont(14, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HarnessTheme.surface.opacity(0.58), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
        }
    }

    private var createExerciseRow: some View {
        Button {
            createQuickExercise()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Create \(newExerciseName)")
                        .font(HarnessTheme.bodyFont(15, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(1)

                    Text("Add details later")
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Create new exercise \(newExerciseName)")
    }

    private func createQuickExercise() {
        guard !newExerciseName.isEmpty else { return }
        let exercise = Exercise(name: String(newExerciseName.prefix(160)), specSource: "user")
        modelContext.insert(exercise)
        do {
            try modelContext.save()
            onSelect(exercise)
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func exerciseListRow(_ exercise: Exercise, isLast: Bool) -> some View {
        VStack(spacing: 0) {
            exerciseRow(exercise)

            if !isLast {
                Divider()
                    .overlay(.white.opacity(0.08))
                    .padding(.leading, 14)
            }
        }
    }

    private func exerciseRow(_ exercise: Exercise) -> some View {
        Button {
            onSelect(exercise)
            dismiss()
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(exercise.name)
                        .font(HarnessTheme.bodyFont(15, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Text(detailText(for: exercise))
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }

                Spacer(minLength: 0)

                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(HarnessTheme.background.opacity(0.45), in: Circle())
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(exercise.name)")
        .accessibilityValue(detailText(for: exercise))
    }

    private func detailText(for exercise: Exercise) -> String {
        let detail = [
            exercise.movementPattern,
            exercise.equipment,
            exercise.implement
        ]
        .compactMap { value in
            let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
        .joined(separator: " · ")
        return detail.isEmpty ? exercise.category.capitalized : detail
    }

    private func normalized(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }

}
private struct WorkoutExerciseHistorySheet: View {
    let currentExercise: SessionExercise
    @Query(sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    private var attempts: [ExerciseHistoryAttempt] {
        ExerciseHistoryBuilder.attempts(for: currentExercise, in: sessions)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header

                    if attempts.isEmpty {
                        emptyState
                    } else {
                        VStack(spacing: 0) {
                            ForEach(attempts) { attempt in
                                ExerciseHistoryAttemptView(attempt: attempt)

                                if attempt.id != attempts.last?.id {
                                    Divider()
                                        .overlay(HarnessTheme.divider)
                                }
                            }
                        }
                        .padding(.top, 14)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .background(HarnessTheme.background.ignoresSafeArea())
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(currentExercise.exercise?.name ?? "Exercise")
                .font(HarnessTheme.sessionDetailsFont(32))
                .foregroundStyle(HarnessTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .accessibilityAddTraits(.isHeader)

            Text(attempts.isEmpty ? "No previous sets" : "\(attempts.count) previous \(attempts.count == 1 ? "workout" : "workouts")")
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .lineLimit(1)
        }
    }

    private var emptyState: some View {
        Text("Log today’s sets. They’ll appear here next time.")
            .font(HarnessTheme.bodyFont(15, weight: .medium))
            .foregroundStyle(HarnessTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExerciseHistoryAttemptView: View {
    let attempt: ExerciseHistoryAttempt

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(attempt.dateText)
                    .font(HarnessTheme.bodyFont(16, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(1)

                Text(attempt.sessionTitle)
                    .font(HarnessTheme.captionFont(11, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .lineLimit(1)
            }

            VStack(spacing: 0) {
                ForEach(attempt.sets) { set in
                    ExerciseHistorySetRow(set: set)
                }
            }
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ExerciseHistorySetRow: View {
    let set: ExerciseHistorySet

    var body: some View {
        HStack(spacing: 12) {
            Text("Set \(set.setNumber)")
                .font(HarnessTheme.captionFont(12, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)
                .frame(width: 48, alignment: .leading)

            Text("\(set.reps) reps")
                .font(HarnessTheme.bodyFont(14, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)
                .monospacedDigit()

            Spacer(minLength: 12)

            Text(ExerciseHistoryFormat.pounds(set.weightLb))
                .font(HarnessTheme.bodyFont(14, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(minHeight: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Set \(set.setNumber), \(set.reps) reps at \(ExerciseHistoryFormat.pounds(set.weightLb))")
    }
}

private struct ExerciseHistoryAttempt: Identifiable {
    let id: UUID
    let sessionTitle: String
    let date: Date
    let sets: [ExerciseHistorySet]

    var dateText: String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

private struct ExerciseHistorySet: Identifiable {
    let id: UUID
    let setNumber: Int
    let reps: Int
    let weightLb: Double

    init(set: WorkoutSet) {
        id = set.id
        setNumber = set.setNumber
        reps = set.reps
        weightLb = set.weightLb
    }
}

private enum ExerciseHistoryBuilder {
    static func attempts(for currentExercise: SessionExercise, in sessions: [WorkoutSession]) -> [ExerciseHistoryAttempt] {
        let currentExerciseID = currentExercise.exercise?.id
        let currentName = normalizedName(currentExercise.exercise?.name)

        return sessions.flatMap { session in
            session.sessionExercises.compactMap { candidate -> ExerciseHistoryAttempt? in
                guard candidate.id != currentExercise.id else { return nil }
                guard matches(candidate, currentExerciseID: currentExerciseID, currentName: currentName) else { return nil }

                let sets = candidate.sets
                    .sorted { $0.setNumber < $1.setNumber }
                    .map { ExerciseHistorySet(set: $0) }
                guard !sets.isEmpty else { return nil }

                return ExerciseHistoryAttempt(
                    id: candidate.id,
                    sessionTitle: session.displayTitle,
                    date: candidate.completedAt ?? candidate.startedAt ?? session.startedAt,
                    sets: sets
                )
            }
        }
        .sorted { $0.date > $1.date }
    }

    private static func matches(
        _ candidate: SessionExercise,
        currentExerciseID: UUID?,
        currentName: String
    ) -> Bool {
        if let currentExerciseID, candidate.exercise?.id == currentExerciseID {
            return true
        }
        return !currentName.isEmpty && normalizedName(candidate.exercise?.name) == currentName
    }

    private static func normalizedName(_ value: String?) -> String {
        value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
    }
}

private enum ExerciseHistoryFormat {
    static func pounds(_ value: Double) -> String {
        "\(decimal(value)) lb"
    }

    static func decimal(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.1f", value)
    }
}

private struct WorkoutSetNumberField: View {
    let title: String
    @Binding var text: String
    let keyboardType: UIKeyboardType
    @FocusState.Binding var focusedInput: WorkoutSetInputField?
    let field: WorkoutSetInputField

    var body: some View {
        TextField(title, text: $text)
            .focused($focusedInput, equals: field)
            .keyboardType(keyboardType)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.system(size: 16, weight: .semibold, design: .default))
            .foregroundStyle(HarnessTheme.textPrimary)
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(height: 38)
            .background(HarnessTheme.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topLeading) {
                Text(title)
                    .font(HarnessTheme.captionFont(9, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .padding(.leading, 8)
                    .padding(.top, 5)
                    .allowsHitTesting(false)
            }
            .accessibilityLabel(title)
    }
}

private enum WorkoutSetInputField: Hashable {
    case reps
    case weight
    case loggedReps(UUID)
    case loggedWeight(UUID)
}

#Preview {
    let session = WorkoutSession(title: "Pull Day")
    let curls = Exercise(name: "Bicep Curl")
    let rows = Exercise(name: "Seated Row")

    let active = SessionExercise(session: session, exercise: curls, sortOrder: 1, startedAt: .now)
    active.sets = [
        WorkoutSet(sessionExercise: active, setNumber: 1, reps: 12, weightLb: 25),
        WorkoutSet(sessionExercise: active, setNumber: 2, reps: 10, weightLb: 25),
    ]

    let previous = SessionExercise(session: session, exercise: rows, sortOrder: 0, startedAt: .now.addingTimeInterval(-1200), completedAt: .now.addingTimeInterval(-300))
    previous.sets = [
        WorkoutSet(sessionExercise: previous, setNumber: 1, reps: 15, weightLb: 90),
    ]

    session.sessionExercises = [previous, active]

    return ZStack {
        HarnessTheme.background.ignoresSafeArea()
        HarnessActiveSessionBanner(
            session: session,
            plan: WorkoutSessionPlan(
                focus: nil,
                title: session.displayTitle,
                rationale: "Preview",
                exercises: [
                    WorkoutExercisePlan(
                        exerciseId: curls.id,
                        exerciseName: curls.name,
                        sets: [
                            WorkoutSetTarget(reps: 12, weightLb: 25),
                            WorkoutSetTarget(reps: 10, weightLb: 25),
                        ]
                    )
                ],
                basedOnSessionId: nil,
                basedOnSessionDate: nil,
                isColdStart: false
            ),
            controlsState: HarnessWorkoutControlsState(),
            onStop: {}
        )
            .padding(.horizontal, 16)
    }
    .preferredColorScheme(.dark)
}

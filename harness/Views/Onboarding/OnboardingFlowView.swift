import Foundation
import SwiftData
import SwiftUI

struct OnboardingFlowView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Exercise.name) private var exerciseCatalog: [Exercise]

    @FocusState private var isExerciseSearchFocused: Bool

    @State private var step: OnboardingStep = .days
    @State private var trainingDayCount = 3
    @State private var selectedPriorityMuscleIDs: Set<String> = []
    @State private var selectedTrainingMuscleIDs: Set<String> = Set(OnboardingMuscleGroup.defaultSelectedIDs)
    @State private var exerciseSelectionsByMuscle: [String: [OnboardingDraftExercise]] = [:]
    @State private var exerciseSearchText = ""
    @State private var draftDays: [OnboardingDraftDay] = []
    @State private var errorMessage: String?
    @State private var isDraftingExercise = false
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case .days:
                daysStep
            case .priorities:
                prioritiesStep
            case .muscles:
                musclesStep
            case .exercises(let index):
                exerciseStep(index: index)
            case .review:
                reviewStep
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(HarnessTheme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.9), value: step)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.88), value: trainingDayCount)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.9), value: selectedPriorityMuscleIDs)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.9), value: selectedTrainingMuscleIDs)
        .onChange(of: step) { _, _ in
            exerciseSearchText = ""
            isExerciseSearchFocused = false
        }
        .alert(
            "Routine setup",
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

    private var daysStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 18)

            header(
                title: "How many training days?",
                subtitle: "Pick the number of workouts in your loop."
            )

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(1...7, id: \.self) { count in
                    dayCountButton(count)
                }
            }

            primaryButton(title: "Choose priorities", systemImage: "arrow.right") {
                step = .priorities
            }

            Spacer(minLength: 18)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private var prioritiesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 14)

            header(
                title: "What should grow fastest?",
                subtitle: "\(selectedPriorityMuscleIDs.count) priority muscle groups"
            )

            ScrollView {
                muscleSelectionGrid(
                    selectedIDs: selectedPriorityMuscleIDs,
                    lockedIDs: [],
                    action: togglePriorityMuscle
                )
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                iconButton(systemImage: "arrow.left", label: "Back") {
                    step = .days
                }

                secondaryButton(title: "Skip", systemImage: "forward") {
                    step = .muscles
                }

                primaryButton(title: "Choose muscles", systemImage: "arrow.right") {
                    selectedTrainingMuscleIDs.formUnion(selectedPriorityMuscleIDs)
                    step = .muscles
                }
            }

            Spacer(minLength: 14)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private var musclesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 14)

            header(
                title: "What do you want to train?",
                subtitle: "\(selectedTrainingMuscleIDs.count) selected, \(selectedPriorityMuscleIDs.count) prioritized"
            )

            HStack(spacing: 10) {
                compactActionButton(title: "All", systemImage: "checkmark.circle") {
                    selectedTrainingMuscleIDs = Set(OnboardingMuscleGroup.all.map(\.id))
                }

                compactActionButton(title: "Priority only", systemImage: "star.circle") {
                    selectedTrainingMuscleIDs = selectedPriorityMuscleIDs
                }
            }

            ScrollView {
                muscleSelectionGrid(
                    selectedIDs: selectedTrainingMuscleIDs,
                    lockedIDs: selectedPriorityMuscleIDs,
                    action: toggleTrainingMuscle
                )
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                iconButton(systemImage: "arrow.left", label: "Back") {
                    step = .priorities
                }

                primaryButton(title: "Pick exercises", systemImage: "arrow.right") {
                    selectedTrainingMuscleIDs.formUnion(selectedPriorityMuscleIDs)
                    pruneExerciseSelections()
                    guard !selectedTrainingMuscles.isEmpty else {
                        errorMessage = "Choose at least one muscle group to train."
                        return
                    }
                    moveToExercise(index: 0)
                }
            }

            Spacer(minLength: 14)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private func exerciseStep(index: Int) -> some View {
        let muscles = selectedTrainingMuscles
        let group = muscles[safe: index] ?? muscles.first
        let progressText = group.map { "\(index + 1) of \(muscles.count) - \(selectionCount(for: $0)) selected" } ?? "No muscle selected"

        return VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 12)

            if let group {
                header(
                    title: group.name,
                    subtitle: progressText
                )

                selectedExerciseShelf(for: group)
                searchField(placeholder: "Search \(group.name.lowercased()) exercises")
                exerciseCatalogList(for: group)

                HStack(spacing: 10) {
                    iconButton(systemImage: "arrow.left", label: "Back") {
                        moveBackFromExercise(index: index)
                    }

                    secondaryButton(title: "Skip", systemImage: "forward") {
                        moveForwardFromExercise(index: index)
                    }

                    primaryButton(
                        title: index == muscles.count - 1 ? "Create plan" : "Next",
                        systemImage: index == muscles.count - 1 ? "sparkles" : "arrow.right"
                    ) {
                        moveForwardFromExercise(index: index)
                    }
                }
            } else {
                header(
                    title: "Choose muscles",
                    subtitle: "Select at least one muscle group."
                )

                primaryButton(title: "Back to muscles", systemImage: "arrow.left") {
                    step = .muscles
                }
            }

            Spacer(minLength: 12)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 14)

            header(
                title: "Check the plan",
                subtitle: "\(trainingDayCount) days, \(selectedTrainingMuscles.count) muscle groups."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(draftDays) { day in
                        routineDayCard(day)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            HStack(spacing: 10) {
                iconButton(systemImage: "pencil", label: "Edit") {
                    let lastIndex = max(0, selectedTrainingMuscles.count - 1)
                    moveToExercise(index: lastIndex)
                }

                Button(action: saveRoutine) {
                    HStack(spacing: 10) {
                        if isSaving {
                            ProgressView()
                                .tint(HarnessTheme.background)
                        } else {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                        }
                        Text("Save routine")
                            .font(HarnessTheme.bodyFont(17, weight: .semibold))
                    }
                    .foregroundStyle(HarnessTheme.background.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(HarnessTheme.textPrimary, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }

            Spacer(minLength: 14)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }

    private func dayCountButton(_ count: Int) -> some View {
        Button {
            trainingDayCount = count
        } label: {
            VStack(spacing: 4) {
                Text("\(count)")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(count == 1 ? "day" : "days")
                    .font(HarnessTheme.captionFont(11, weight: .medium))
                    .foregroundStyle(trainingDayCount == count ? HarnessTheme.background.opacity(0.62) : HarnessTheme.textSecondary)
            }
            .foregroundStyle(trainingDayCount == count ? HarnessTheme.background.opacity(0.92) : HarnessTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(trainingDayCount == count ? HarnessTheme.textPrimary : .white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) training \(count == 1 ? "day" : "days")")
    }

    private func muscleSelectionGrid(
        selectedIDs: Set<String>,
        lockedIDs: Set<String>,
        action: @escaping (OnboardingMuscleGroup) -> Void
    ) -> some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(OnboardingMuscleGroup.sections) { section in
                VStack(alignment: .leading, spacing: 10) {
                    Text(section.title)
                        .font(HarnessTheme.captionFont(12, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .textCase(.uppercase)

                    FlowLayout(spacing: 8, rowSpacing: 8) {
                        ForEach(section.groups) { group in
                            muscleToggleButton(
                                group,
                                isSelected: selectedIDs.contains(group.id),
                                isLocked: lockedIDs.contains(group.id),
                                action: { action(group) }
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func muscleToggleButton(
        _ group: OnboardingMuscleGroup,
        isSelected: Bool,
        isLocked: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: isLocked ? "lock.fill" : (isSelected ? "checkmark.circle.fill" : "circle"))
                    .font(.system(size: 13, weight: .semibold))
                Text(group.name)
                    .font(HarnessTheme.bodyFont(13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? HarnessTheme.background.opacity(0.92) : HarnessTheme.textPrimary)
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(isSelected ? HarnessTheme.textPrimary : .white.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityLabel(group.name)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private func selectedExerciseShelf(for group: OnboardingMuscleGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            let selections = selections(for: group)
            if selections.isEmpty {
                Text("No favorites selected for \(group.name.lowercased()).")
                    .font(HarnessTheme.bodyFont(14, weight: .medium))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                FlowLayout(spacing: 8, rowSpacing: 8) {
                    ForEach(selections) { selection in
                        selectedExerciseChip(selection, group: group)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func selectedExerciseChip(_ selection: OnboardingDraftExercise, group: OnboardingMuscleGroup) -> some View {
        Button {
            removeSelection(selection, from: group)
        } label: {
            HStack(spacing: 7) {
                Text(selection.displayName)
                    .font(HarnessTheme.bodyFont(13, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(HarnessTheme.textPrimary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(.white.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(selection.displayName)")
    }

    private func searchField(placeholder: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(HarnessTheme.textSecondary)

            TextField(placeholder, text: $exerciseSearchText)
                .font(HarnessTheme.bodyFont(16, weight: .medium))
                .foregroundStyle(HarnessTheme.textPrimary)
                .tint(HarnessTheme.textPrimary)
                .textInputAutocapitalization(.words)
                .focused($isExerciseSearchFocused)

            if !exerciseSearchText.isEmpty {
                Button {
                    exerciseSearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func exerciseCatalogList(for group: OnboardingMuscleGroup) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                addNewExerciseButton(for: group)

                if let validationMatch = validationMatch(for: group) {
                    validationMatchRow(validationMatch, group: group)
                }

                ForEach(visibleCatalogExercises(for: group)) { exercise in
                    catalogExerciseRow(exercise, group: group)
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    private func addNewExerciseButton(for group: OnboardingMuscleGroup) -> some View {
        Button {
            addNewExerciseButtonTapped(for: group)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Image(systemName: cleanSearchText.isEmpty ? "plus.circle" : "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .opacity(isDraftingExercise ? 0 : 1)

                    ProgressView()
                        .controlSize(.small)
                        .tint(HarnessTheme.textPrimary)
                        .opacity(isDraftingExercise ? 1 : 0)
                }
                .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(isDraftingExercise ? "Checking exercise" : "Add \(group.name.lowercased()) exercise")
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                    Text(cleanSearchText.isEmpty ? "Search or describe exercise" : cleanSearchText)
                        .font(HarnessTheme.bodyFont(15, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDraftingExercise)
        .accessibilityLabel("Add new exercise")
    }

    private func validationMatchRow(_ exercise: Exercise, group: OnboardingMuscleGroup) -> some View {
        Button {
            selectCatalogExercise(exercise, for: group)
            exerciseSearchText = ""
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected(exercise, in: group) ? "checkmark.circle.fill" : "arrow.down.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Use matching exercise")
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                    Text(exercise.name)
                        .font(HarnessTheme.bodyFont(15, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 58)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func catalogExerciseRow(_ exercise: Exercise, group: OnboardingMuscleGroup) -> some View {
        Button {
            toggleCatalogExercise(exercise, for: group)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected(exercise, in: group) ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isSelected(exercise, in: group) ? HarnessTheme.textPrimary : HarnessTheme.textSecondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name)
                        .font(HarnessTheme.bodyFont(15, weight: .semibold))
                        .foregroundStyle(HarnessTheme.textPrimary.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)

                    Text(exercise.category)
                        .font(HarnessTheme.captionFont(11, weight: .medium))
                        .foregroundStyle(HarnessTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .background(.white.opacity(isSelected(exercise, in: group) ? 0.075 : 0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func routineDayCard(_ day: OnboardingDraftDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(day.title)
                    .font(HarnessTheme.bodyFont(17, weight: .semibold))
                    .foregroundStyle(HarnessTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 0)

                Text("\(day.exercises.count)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(HarnessTheme.textSecondary)
                    .frame(width: 30, height: 26)
                    .background(.white.opacity(0.07), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(day.exercises) { exercise in
                    HStack(spacing: 10) {
                        Image(systemName: selectedPriorityMuscleIDs.contains(exercise.muscleGroupID) ? "star.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(HarnessTheme.textSecondary)
                            .frame(width: 20)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.displayName)
                                .font(HarnessTheme.bodyFont(15, weight: .semibold))
                                .foregroundStyle(HarnessTheme.textPrimary.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)

                            Text(exercise.muscleGroupName)
                                .font(HarnessTheme.captionFont(11, weight: .medium))
                                .foregroundStyle(HarnessTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func header(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(HarnessTheme.sessionDetailsFont(32))
                .foregroundStyle(HarnessTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.82)

            Text(subtitle)
                .font(HarnessTheme.bodyFont(14, weight: .medium))
                .foregroundStyle(HarnessTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }

    private func primaryButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .bold))
                Text(title)
                    .font(HarnessTheme.bodyFont(17, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(HarnessTheme.background.opacity(0.92))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(HarnessTheme.textPrimary, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func secondaryButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .bold))
                Text(title)
                    .font(HarnessTheme.bodyFont(15, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .foregroundStyle(HarnessTheme.textPrimary)
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(.white.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func compactActionButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(HarnessTheme.bodyFont(13, weight: .semibold))
            }
            .foregroundStyle(HarnessTheme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(.white.opacity(0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(HarnessTheme.textPrimary)
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.07), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func togglePriorityMuscle(_ group: OnboardingMuscleGroup) {
        if selectedPriorityMuscleIDs.contains(group.id) {
            selectedPriorityMuscleIDs.remove(group.id)
        } else {
            selectedPriorityMuscleIDs.insert(group.id)
            selectedTrainingMuscleIDs.insert(group.id)
        }
    }

    private func toggleTrainingMuscle(_ group: OnboardingMuscleGroup) {
        guard !selectedPriorityMuscleIDs.contains(group.id) else { return }
        if selectedTrainingMuscleIDs.contains(group.id) {
            selectedTrainingMuscleIDs.remove(group.id)
        } else {
            selectedTrainingMuscleIDs.insert(group.id)
        }
    }

    private func moveToExercise(index: Int) {
        let boundedIndex = min(max(index, 0), max(0, selectedTrainingMuscles.count - 1))
        step = .exercises(boundedIndex)
    }

    private func moveBackFromExercise(index: Int) {
        if index <= 0 {
            step = .muscles
        } else {
            moveToExercise(index: index - 1)
        }
    }

    private func moveForwardFromExercise(index: Int) {
        let muscles = selectedTrainingMuscles
        if index >= muscles.count - 1 {
            generatePlan()
        } else {
            moveToExercise(index: index + 1)
        }
    }

    private func generatePlan() {
        let muscles = selectedTrainingMuscles
        guard !muscles.isEmpty else {
            errorMessage = "Choose at least one muscle group to train."
            return
        }

        draftDays = WorkoutPlanGenerator.generate(
            dayCount: trainingDayCount,
            muscleGroups: muscles,
            priorityMuscleIDs: selectedPriorityMuscleIDs,
            exercisesByMuscle: planReadySelections(for: muscles)
        )
        step = .review
    }

    private func saveRoutine() {
        guard !draftDays.isEmpty, !isSaving else { return }
        isSaving = true

        do {
            try OnboardingRoutineStore.save(days: draftDays, in: modelContext)
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
            isSaving = false
        }
    }

    private func toggleCatalogExercise(_ exercise: Exercise, for group: OnboardingMuscleGroup) {
        let key = OnboardingExerciseMatcher.normalizedName(exercise.name)
        if isSelected(exercise, in: group) {
            exerciseSelectionsByMuscle[group.id, default: []].removeAll {
                $0.matchedExercise?.id == exercise.id
                    || OnboardingExerciseMatcher.normalizedName($0.displayName) == key
            }
        } else {
            selectCatalogExercise(exercise, for: group)
        }
    }

    private func selectCatalogExercise(_ exercise: Exercise, for group: OnboardingMuscleGroup) {
        let key = OnboardingExerciseMatcher.normalizedName(exercise.name)
        guard !selections(for: group).contains(where: {
            $0.matchedExercise?.id == exercise.id
                || OnboardingExerciseMatcher.normalizedName($0.displayName) == key
        }) else { return }
        exerciseSelectionsByMuscle[group.id, default: []].append(
            OnboardingDraftExercise(
                rawName: exercise.name,
                matchedExercise: exercise,
                muscleGroupID: group.id,
                muscleGroupName: group.name
            )
        )
    }

    private func addNewExerciseButtonTapped(for group: OnboardingMuscleGroup) {
        guard !isDraftingExercise else { return }
        guard !cleanSearchText.isEmpty else {
            isExerciseSearchFocused = true
            return
        }
        draftExerciseWithAI(for: group)
    }

    private func draftExerciseWithAI(for group: OnboardingMuscleGroup) {
        let input = cleanSearchText
        guard !input.isEmpty, !isDraftingExercise else { return }

        if let validationMatch = validationMatch(for: group) {
            selectCatalogExercise(validationMatch, for: group)
            exerciseSearchText = ""
            return
        }

        isDraftingExercise = true
        let catalog = groupMatchedCatalog(for: group)

        Task { @MainActor in
            defer { isDraftingExercise = false }

            do {
                let outcome = try await OnboardingExerciseAIDrafter.resolve(
                    input: input,
                    catalog: catalog
                )
                applyExerciseDraftOutcome(outcome, for: group)
            } catch {
                if let localized = error as? LocalizedError, let description = localized.errorDescription {
                    errorMessage = description
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func applyExerciseDraftOutcome(_ outcome: OnboardingExerciseDraftOutcome, for group: OnboardingMuscleGroup) {
        switch outcome {
        case .existing(let exercise):
            selectCatalogExercise(exercise, for: group)
            exerciseSearchText = ""

        case .newDraft(let name):
            let canonicalName = OnboardingExerciseMatcher.titleCasedExerciseName(name)
            let key = OnboardingExerciseMatcher.normalizedName(canonicalName)
            guard !selections(for: group).contains(where: {
                OnboardingExerciseMatcher.normalizedName($0.displayName) == key
            }) else {
                exerciseSearchText = ""
                return
            }

            exerciseSelectionsByMuscle[group.id, default: []].append(
                OnboardingDraftExercise(
                    rawName: canonicalName,
                    matchedExercise: nil,
                    muscleGroupID: group.id,
                    muscleGroupName: group.name
                )
            )
            exerciseSearchText = ""

        case .rejected(let message):
            errorMessage = message
        }
    }

    private func removeSelection(_ selection: OnboardingDraftExercise, from group: OnboardingMuscleGroup) {
        exerciseSelectionsByMuscle[group.id, default: []].removeAll { $0.id == selection.id }
    }

    private func isSelected(_ exercise: Exercise, in group: OnboardingMuscleGroup) -> Bool {
        let key = OnboardingExerciseMatcher.normalizedName(exercise.name)
        return selections(for: group).contains {
            $0.matchedExercise?.id == exercise.id
                || OnboardingExerciseMatcher.normalizedName($0.displayName) == key
        }
    }

    private func selectionCount(for group: OnboardingMuscleGroup) -> Int {
        selections(for: group).count
    }

    private func selections(for group: OnboardingMuscleGroup) -> [OnboardingDraftExercise] {
        exerciseSelectionsByMuscle[group.id] ?? []
    }

    private func planReadySelections(for muscles: [OnboardingMuscleGroup]) -> [String: [OnboardingDraftExercise]] {
        Dictionary(uniqueKeysWithValues: muscles.map { group in
            let selected = selections(for: group)
            return (group.id, selected.isEmpty ? defaultDraftExercises(for: group) : selected)
        })
    }

    private func defaultDraftExercises(for group: OnboardingMuscleGroup) -> [OnboardingDraftExercise] {
        let candidates = group.defaultExerciseNames.compactMap { defaultName -> OnboardingDraftExercise? in
            if let match = OnboardingExerciseMatcher.matchExercise(defaultName, catalog: exerciseCatalog) {
                return OnboardingDraftExercise(
                    rawName: match.name,
                    matchedExercise: match,
                    muscleGroupID: group.id,
                    muscleGroupName: group.name
                )
            }

            return OnboardingDraftExercise(
                rawName: defaultName,
                matchedExercise: nil,
                muscleGroupID: group.id,
                muscleGroupName: group.name
            )
        }

        if !candidates.isEmpty {
            return Array(candidates.prefix(2))
        }

        if let fallback = filteredCatalog(for: group).first {
            return [
                OnboardingDraftExercise(
                    rawName: fallback.name,
                    matchedExercise: fallback,
                    muscleGroupID: group.id,
                    muscleGroupName: group.name
                )
            ]
        }

        return [
            OnboardingDraftExercise(
                rawName: "\(group.name) Exercise",
                matchedExercise: nil,
                muscleGroupID: group.id,
                muscleGroupName: group.name
            )
        ]
    }

    private func pruneExerciseSelections() {
        let allowedIDs = selectedTrainingMuscleIDs.union(selectedPriorityMuscleIDs)
        exerciseSelectionsByMuscle = exerciseSelectionsByMuscle.filter { allowedIDs.contains($0.key) }
    }

    private var selectedTrainingMuscles: [OnboardingMuscleGroup] {
        OnboardingMuscleGroup.all.filter { selectedTrainingMuscleIDs.contains($0.id) }
    }

    private var cleanSearchText: String {
        exerciseSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func filteredCatalog(for group: OnboardingMuscleGroup) -> [Exercise] {
        let query = OnboardingExerciseMatcher.normalizedName(cleanSearchText)
        let source = groupMatchedCatalog(for: group)

        guard !query.isEmpty else {
            return Array(source.prefix(80))
        }

        return source.filter { exercise in
            let exerciseName = OnboardingExerciseMatcher.normalizedName(exercise.name)
            return exerciseName.contains(query) || query.contains(exerciseName)
        }
    }

    private func groupMatchedCatalog(for group: OnboardingMuscleGroup) -> [Exercise] {
        exerciseCatalog
            .filter { group.matches($0) }
            .sorted { lhs, rhs in
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func visibleCatalogExercises(for group: OnboardingMuscleGroup) -> [Exercise] {
        guard let validationMatch = validationMatch(for: group) else { return filteredCatalog(for: group) }
        return filteredCatalog(for: group).filter { $0.id != validationMatch.id }
    }

    private func validationMatch(for group: OnboardingMuscleGroup) -> Exercise? {
        guard !cleanSearchText.isEmpty else { return nil }
        return OnboardingExerciseMatcher.matchExercise(cleanSearchText, catalog: groupMatchedCatalog(for: group))
    }
}

private enum OnboardingStep: Hashable {
    case days
    case priorities
    case muscles
    case exercises(Int)
    case review
}

private struct OnboardingMuscleSection: Identifiable {
    let id: String
    let title: String
    let groups: [OnboardingMuscleGroup]
}

private struct OnboardingMuscleGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let catalogCategories: Set<String>
    let keywords: [String]
    let excludedKeywords: [String]
    let defaultExerciseNames: [String]

    init(
        id: String,
        name: String,
        region: String,
        catalogCategories: Set<String>,
        keywords: [String],
        excludedKeywords: [String] = [],
        defaultExerciseNames: [String]
    ) {
        self.id = id
        self.name = name
        self.region = region
        self.catalogCategories = catalogCategories
        self.keywords = keywords
        self.excludedKeywords = excludedKeywords
        self.defaultExerciseNames = defaultExerciseNames
    }

    func matches(_ exercise: Exercise) -> Bool {
        let category = OnboardingExerciseMatcher.normalizedName(exercise.category)
        let name = OnboardingExerciseMatcher.normalizedName(exercise.name)
        let excluded = excludedKeywords
            .map { OnboardingExerciseMatcher.normalizedName($0) }
            .contains(where: { name.contains($0) })
        guard !excluded else { return false }

        return catalogCategories.contains(category)
            || keywords
                .map { OnboardingExerciseMatcher.normalizedName($0) }
                .contains(where: { name.contains($0) })
    }

    static let sections: [OnboardingMuscleSection] = [
        OnboardingMuscleSection(
            id: "chest",
            title: "Chest",
            groups: [
                OnboardingMuscleGroup(
                    id: "upper_chest",
                    name: "Upper Chest",
                    region: "Chest",
                    catalogCategories: [],
                    keywords: ["incline", "upper chest"],
                    defaultExerciseNames: ["Incline Bench Press", "Incline Dumbbell Press"]
                ),
                OnboardingMuscleGroup(
                    id: "mid_chest",
                    name: "Mid Chest",
                    region: "Chest",
                    catalogCategories: [],
                    keywords: ["bench", "chest press", "push up", "pec deck", "fly"],
                    defaultExerciseNames: ["Bench Press", "Machine Chest Press"]
                ),
                OnboardingMuscleGroup(
                    id: "lower_chest",
                    name: "Lower Chest",
                    region: "Chest",
                    catalogCategories: [],
                    keywords: ["dip", "decline"],
                    defaultExerciseNames: ["Dip", "Cable Fly"]
                )
            ]
        ),
        OnboardingMuscleSection(
            id: "back",
            title: "Back",
            groups: [
                OnboardingMuscleGroup(
                    id: "lats",
                    name: "Lats",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["lat", "pulldown", "pull up", "chin up", "straight arm"],
                    defaultExerciseNames: ["Lat Pulldown", "Pull-Up"]
                ),
                OnboardingMuscleGroup(
                    id: "upper_back",
                    name: "Upper Back",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["face pull", "reverse", "rear delt", "upper back"],
                    defaultExerciseNames: ["Face Pull", "Reverse Pec Deck"]
                ),
                OnboardingMuscleGroup(
                    id: "mid_back",
                    name: "Mid Back",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["row", "t bar", "seated cable", "chest supported"],
                    defaultExerciseNames: ["Seated Cable Row", "Chest-Supported Row"]
                ),
                OnboardingMuscleGroup(
                    id: "lower_back",
                    name: "Lower Back",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["back extension", "deadlift", "romanian"],
                    defaultExerciseNames: ["Back Extension", "Romanian Deadlift"]
                ),
                OnboardingMuscleGroup(
                    id: "traps",
                    name: "Traps",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["shrug", "upright row", "trap"],
                    defaultExerciseNames: ["Shrug", "Dumbbell Shrug"]
                ),
                OnboardingMuscleGroup(
                    id: "neck",
                    name: "Neck",
                    region: "Back",
                    catalogCategories: [],
                    keywords: ["neck"],
                    defaultExerciseNames: ["Neck Flexion", "Neck Extension"]
                )
            ]
        ),
        OnboardingMuscleSection(
            id: "shoulders",
            title: "Shoulders",
            groups: [
                OnboardingMuscleGroup(
                    id: "front_delts",
                    name: "Front Delts",
                    region: "Shoulders",
                    catalogCategories: [],
                    keywords: ["front raise", "overhead press", "shoulder press", "arnold"],
                    defaultExerciseNames: ["Dumbbell Shoulder Press", "Front Raise"]
                ),
                OnboardingMuscleGroup(
                    id: "side_delts",
                    name: "Side Delts",
                    region: "Shoulders",
                    catalogCategories: [],
                    keywords: ["lateral raise", "side delt"],
                    defaultExerciseNames: ["Lateral Raise", "Cable Lateral Raise"]
                ),
                OnboardingMuscleGroup(
                    id: "rear_delts",
                    name: "Rear Delts",
                    region: "Shoulders",
                    catalogCategories: [],
                    keywords: ["rear delt", "reverse pec", "reverse cable", "face pull"],
                    defaultExerciseNames: ["Rear Delt Fly", "Reverse Pec Deck"]
                )
            ]
        ),
        OnboardingMuscleSection(
            id: "arms",
            title: "Arms",
            groups: [
                OnboardingMuscleGroup(
                    id: "biceps",
                    name: "Biceps",
                    region: "Arms",
                    catalogCategories: [],
                    keywords: ["curl", "bicep", "chin up"],
                    excludedKeywords: ["wrist", "forearm", "reverse curl"],
                    defaultExerciseNames: ["Dumbbell Curl", "Hammer Curl", "Hammer Preacher Curl"]
                ),
                OnboardingMuscleGroup(
                    id: "triceps",
                    name: "Triceps",
                    region: "Arms",
                    catalogCategories: [],
                    keywords: ["tricep", "skull crusher", "close grip", "dip", "pushdown"],
                    defaultExerciseNames: ["Triceps Pushdown", "Overhead Triceps Extension"]
                ),
                OnboardingMuscleGroup(
                    id: "forearms",
                    name: "Forearms",
                    region: "Arms",
                    catalogCategories: [],
                    keywords: ["wrist", "wrist extension", "reverse curl", "forearm", "carry", "farmer"],
                    defaultExerciseNames: ["Dumbbell Wrist Curl", "Dumbbell Wrist Extension", "Barbell Reverse Curl"]
                )
            ]
        ),
        OnboardingMuscleSection(
            id: "core",
            title: "Core",
            groups: [
                OnboardingMuscleGroup(
                    id: "core",
                    name: "Core",
                    region: "Core",
                    catalogCategories: [],
                    keywords: ["plank", "crunch", "sit up", "leg raise", "ab wheel", "abdominal"],
                    defaultExerciseNames: ["Machine Crunch", "Plank"]
                ),
                OnboardingMuscleGroup(
                    id: "obliques",
                    name: "Obliques",
                    region: "Core",
                    catalogCategories: [],
                    keywords: ["side plank", "russian", "wood chop", "pallof", "rotary torso", "copenhagen"],
                    defaultExerciseNames: ["Side Plank", "Cable Wood Chop"]
                )
            ]
        ),
        OnboardingMuscleSection(
            id: "legs",
            title: "Legs",
            groups: [
                OnboardingMuscleGroup(
                    id: "quads",
                    name: "Quads",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["squat", "leg press", "leg extension", "lunge", "split squat", "step up"],
                    defaultExerciseNames: ["Squat", "Leg Extension"]
                ),
                OnboardingMuscleGroup(
                    id: "hamstrings",
                    name: "Hamstrings",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["leg curl", "romanian", "deadlift", "hamstring"],
                    defaultExerciseNames: ["Romanian Deadlift", "Seated Leg Curl"]
                ),
                OnboardingMuscleGroup(
                    id: "glutes",
                    name: "Glutes",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["glute", "hip thrust", "bridge", "abduction"],
                    defaultExerciseNames: ["Hip Thrust", "Glute Bridge"]
                ),
                OnboardingMuscleGroup(
                    id: "calves",
                    name: "Calves",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["calf"],
                    defaultExerciseNames: ["Calf Raise", "Seated Calf Raise"]
                ),
                OnboardingMuscleGroup(
                    id: "adductors",
                    name: "Adductors",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["adductor", "adduction", "copenhagen"],
                    defaultExerciseNames: ["Hip Adduction Machine", "Copenhagen Plank"]
                ),
                OnboardingMuscleGroup(
                    id: "abductors",
                    name: "Abductors",
                    region: "Legs",
                    catalogCategories: [],
                    keywords: ["abductor", "abduction"],
                    defaultExerciseNames: ["Hip Abduction Machine", "Cable Hip Abduction"]
                )
            ]
        )
    ]

    static var all: [OnboardingMuscleGroup] {
        sections.flatMap(\.groups)
    }

    static var defaultSelectedIDs: [String] {
        all.map(\.id)
    }
}

private struct OnboardingDraftDay: Identifiable {
    let id = UUID()
    let title: String
    let exercises: [OnboardingDraftExercise]
}

private struct OnboardingDraftExercise: Identifiable {
    let id = UUID()
    let rawName: String
    let matchedExercise: Exercise?
    let muscleGroupID: String
    let muscleGroupName: String

    var displayName: String {
        matchedExercise?.name ?? OnboardingExerciseMatcher.titleCasedExerciseName(rawName)
    }
}

private enum OnboardingExerciseDraftOutcome {
    case existing(Exercise)
    case newDraft(String)
    case rejected(String)
}

@MainActor
private enum OnboardingExerciseAIDrafter {
    static func resolve(input rawInput: String, catalog: [Exercise]) async throws -> OnboardingExerciseDraftOutcome {
        let input = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            return .rejected("Describe the exercise you want to add.")
        }

        if let existing = OnboardingExerciseMatcher.matchExercise(input, catalog: catalog) {
            return .existing(existing)
        }

        let response = try await requestAIDraft(input: input, catalog: catalog)

        if let matchedName = clean(response.matchedCatalogName),
           let existing = matchCatalogExercise(named: matchedName, catalog: catalog) {
            return .existing(existing)
        }

        guard response.isExercise != false,
              (response.confidence ?? 0.65) >= 0.35,
              let canonicalName = clean(response.canonicalName) else {
            return .rejected("I couldn't turn that into a clear exercise. Try describing the movement and setup.")
        }

        if let existing = OnboardingExerciseMatcher.matchExercise(canonicalName, catalog: catalog) {
            return .existing(existing)
        }

        return .newDraft(canonicalName)
    }

    private static func requestAIDraft(input: String, catalog: [Exercise]) async throws -> AIExerciseNameResponse {
        let client = HarnessBackendChatClient()
        let text = try await client.streamPlainReply(
            userText: userPrompt(input: input, catalog: catalog),
            system: systemPrompt,
            chatID: "harness-onboarding-exercise-draft"
        )
        return try decodeResponse(from: text)
    }

    private static var systemPrompt: String {
        """
        You normalize messy free-text gym exercise input for onboarding.
        Return JSON only. Do not use markdown.

        Rules:
        - First compare the user's input with the provided existing catalog.
        - If the user means an existing catalog exercise, set matchedCatalogName to the exact catalog name and canonicalName to null.
        - If the user means a real strength-training exercise that is not in the catalog, set canonicalName to an industry-standard exercise name in title case.
        - Prefer common names like "Lat Pulldown", "Dumbbell Romanian Deadlift", "Seated Cable Row", and "Machine Chest Press".
        - Remove user slang, extra prose, rep counts, goals, and uncertainty.
        - Do not invent a specialty variation unless the user clearly described it.
        - If the input is not an exercise, set isExercise to false.

        JSON schema:
        {"isExercise":true,"canonicalName":"Exercise Name or null","matchedCatalogName":"Exact Existing Name or null","confidence":0.0}
        """
    }

    private static func userPrompt(input: String, catalog: [Exercise]) -> String {
        """
        User input:
        \(input)

        Existing exercise catalog:
        \(catalogPromptList(catalog))
        """
    }

    private static func catalogPromptList(_ catalog: [Exercise]) -> String {
        let names = catalog
            .map(\.name)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        guard !names.isEmpty else {
            return "No existing exercises."
        }

        return names
            .prefix(240)
            .map { "- \($0)" }
            .joined(separator: "\n")
    }

    private static func decodeResponse(from text: String) throws -> AIExerciseNameResponse {
        let jsonText = extractJSONObject(from: text)
        guard let data = jsonText.data(using: .utf8) else {
            throw HarnessAssistantError.assistantReplyFailed("AI returned an unreadable exercise draft.")
        }

        do {
            return try JSONDecoder().decode(AIExerciseNameResponse.self, from: data)
        } catch {
            throw HarnessAssistantError.assistantReplyFailed("AI returned an unreadable exercise draft.")
        }
    }

    private static func extractJSONObject(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), trimmed.hasSuffix("}") {
            return trimmed
        }

        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start <= end else {
            return trimmed
        }
        return String(trimmed[start...end])
    }

    private static func matchCatalogExercise(named name: String, catalog: [Exercise]) -> Exercise? {
        let key = OnboardingExerciseMatcher.normalizedName(name)
        return catalog.first { OnboardingExerciseMatcher.normalizedName($0.name) == key }
            ?? OnboardingExerciseMatcher.matchExercise(name, catalog: catalog)
    }

    private static func clean(_ value: String?) -> String? {
        let cleaned = value?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))

        guard let cleaned, !cleaned.isEmpty, cleaned.lowercased() != "null" else {
            return nil
        }
        return String(cleaned.prefix(160))
    }

    private struct AIExerciseNameResponse: Decodable {
        let isExercise: Bool?
        let canonicalName: String?
        let matchedCatalogName: String?
        let confidence: Double?
    }
}

private enum WorkoutPlanGenerator {
    static func generate(
        dayCount: Int,
        muscleGroups: [OnboardingMuscleGroup],
        priorityMuscleIDs: Set<String>,
        exercisesByMuscle: [String: [OnboardingDraftExercise]]
    ) -> [OnboardingDraftDay] {
        guard dayCount > 0 else { return [] }

        var buckets = Array(repeating: [OnboardingDraftExercise](), count: dayCount)
        var dayMuscleIDs = Array(repeating: Set<String>(), count: dayCount)
        let sortedGroups = muscleGroups.sorted { lhs, rhs in
            let lhsPriority = priorityMuscleIDs.contains(lhs.id)
            let rhsPriority = priorityMuscleIDs.contains(rhs.id)
            if lhsPriority != rhsPriority {
                return lhsPriority
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        for group in sortedGroups {
            let choices = exercisesByMuscle[group.id] ?? []
            guard !choices.isEmpty else { continue }

            let targetHits = targetHits(dayCount: dayCount, isPriority: priorityMuscleIDs.contains(group.id))
            for hitIndex in 0..<targetHits {
                let exercise = choices[hitIndex % choices.count]
                let dayIndex = bestDayIndex(
                    for: group,
                    hitIndex: hitIndex,
                    buckets: buckets,
                    dayMuscleIDs: dayMuscleIDs
                )
                buckets[dayIndex].append(exercise)
                dayMuscleIDs[dayIndex].insert(group.id)
            }
        }

        fillEmptyDays(&buckets, dayMuscleIDs: &dayMuscleIDs, fallbackGroups: sortedGroups, exercisesByMuscle: exercisesByMuscle)

        return buckets.enumerated().map { index, exercises in
            OnboardingDraftDay(
                title: title(for: exercises),
                exercises: exercises
            )
        }
    }

    private static func targetHits(dayCount: Int, isPriority: Bool) -> Int {
        guard isPriority else { return 1 }
        switch dayCount {
        case 1...2:
            return dayCount
        case 3:
            return 2
        case 4...5:
            return 3
        default:
            return 4
        }
    }

    private static func bestDayIndex(
        for group: OnboardingMuscleGroup,
        hitIndex: Int,
        buckets: [[OnboardingDraftExercise]],
        dayMuscleIDs: [Set<String>]
    ) -> Int {
        let indices = buckets.indices.sorted { lhs, rhs in
            let lhsHasGroup = dayMuscleIDs[lhs].contains(group.id)
            let rhsHasGroup = dayMuscleIDs[rhs].contains(group.id)
            if lhsHasGroup != rhsHasGroup {
                return !lhsHasGroup
            }
            if buckets[lhs].count != buckets[rhs].count {
                return buckets[lhs].count < buckets[rhs].count
            }
            return abs(lhs - hitIndex) < abs(rhs - hitIndex)
        }
        return indices.first ?? 0
    }

    private static func fillEmptyDays(
        _ buckets: inout [[OnboardingDraftExercise]],
        dayMuscleIDs: inout [Set<String>],
        fallbackGroups: [OnboardingMuscleGroup],
        exercisesByMuscle: [String: [OnboardingDraftExercise]]
    ) {
        guard !fallbackGroups.isEmpty else { return }

        for index in buckets.indices where buckets[index].isEmpty {
            let group = fallbackGroups[index % fallbackGroups.count]
            guard let exercise = exercisesByMuscle[group.id]?.first else { continue }
            buckets[index].append(exercise)
            dayMuscleIDs[index].insert(group.id)
        }
    }

    private static func title(for exercises: [OnboardingDraftExercise]) -> String {
        let focusNames = Array(NSOrderedSet(array: exercises.map(\.muscleGroupName))).compactMap { $0 as? String }
        guard !focusNames.isEmpty else {
            return "Workout"
        }

        return focusNames.prefix(2).joined(separator: " + ")
    }
}

private enum OnboardingRoutineStore {
    @MainActor
    static func save(days: [OnboardingDraftDay], in context: ModelContext) throws {
        let existingDays = try context.fetch(FetchDescriptor<WorkoutRoutineDay>())
        for day in existingDays {
            context.delete(day)
        }

        let existingExercises = try context.fetch(FetchDescriptor<Exercise>())
        var exerciseByName = Dictionary(
            uniqueKeysWithValues: existingExercises.map { (OnboardingExerciseMatcher.normalizedName($0.name), $0) }
        )

        for (dayIndex, draftDay) in days.enumerated() {
            let routineDay = WorkoutRoutineDay(
                title: draftDay.title,
                sortOrder: dayIndex
            )
            context.insert(routineDay)

            for (exerciseIndex, draftExercise) in draftDay.exercises.enumerated() {
                let exercise: Exercise
                if let matched = draftExercise.matchedExercise {
                    exercise = matched
                } else {
                    let name = OnboardingExerciseMatcher.titleCasedExerciseName(draftExercise.rawName)
                    let key = OnboardingExerciseMatcher.normalizedName(name)
                    if let existing = exerciseByName[key] {
                        exercise = existing
                    } else {
                        let created = Exercise(name: name)
                        context.insert(created)
                        exerciseByName[key] = created
                        exercise = created
                    }
                }

                let routineExercise = WorkoutRoutineExercise(
                    routineDay: routineDay,
                    exercise: exercise,
                    sortOrder: exerciseIndex,
                    plannedName: exercise.name
                )
                context.insert(routineExercise)
            }
        }

        let now = Date.now
        var descriptor = FetchDescriptor<OnboardingState>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        let existingState = try context.fetch(descriptor).first
        let state = existingState ?? OnboardingState()
        state.isCompleted = true
        state.completedAt = now
        state.updatedAt = now
        if existingState == nil {
            context.insert(state)
        }

        try context.save()
    }
}

private enum OnboardingExerciseMatcher {
    static func normalizedName(_ name: String) -> String {
        name
            .lowercased()
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "db", with: "dumbbell")
            .replacingOccurrences(of: "bb", with: "barbell")
            .replacingOccurrences(of: "bi ", with: "bicep ")
            .replacingOccurrences(of: "tri ", with: "triceps ")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .map { singularized($0) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func titleCasedExerciseName(_ name: String) -> String {
        let cleaned = name.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        guard !cleaned.isEmpty else { return "Exercise" }
        return cleaned
            .split(separator: " ")
            .map { word in
                let lower = word.lowercased()
                if ["egym", "rdl"].contains(lower) { return lower.uppercased() }
                return lower.prefix(1).uppercased() + String(lower.dropFirst())
            }
            .joined(separator: " ")
    }

    static func matchExercise(_ name: String, catalog: [Exercise]) -> Exercise? {
        let key = normalizedName(aliasExpanded(name))
        guard !key.isEmpty else { return nil }

        if let direct = catalog.first(where: { normalizedName($0.name) == key }) {
            return direct
        }

        if let alias = directAliasMatch(key, catalog: catalog) {
            return alias
        }

        let keyTokens = tokenSet(key)
        return catalog
            .compactMap { exercise -> (exercise: Exercise, score: Double)? in
                let exerciseKey = normalizedName(exercise.name)
                let exerciseTokens = tokenSet(exerciseKey)
                guard !exerciseTokens.isEmpty else { return nil }

                if key.contains(exerciseKey) || exerciseKey.contains(key) {
                    return (exercise, 1)
                }

                let overlap = exerciseTokens.intersection(keyTokens).count
                let score = Double(overlap) / Double(max(exerciseTokens.count, keyTokens.count))
                guard overlap >= 2, score >= 0.55 else { return nil }
                return (exercise, score)
            }
            .sorted { lhs, rhs in
                if lhs.score == rhs.score {
                    return preferredExerciseSort(lhs.exercise, rhs.exercise)
                }
                return lhs.score > rhs.score
            }
            .first?
            .exercise
    }

    static func looksLikeProse(_ value: String) -> Bool {
        let key = normalizedName(value)
        let proseStarts = [
            "i ", "i like", "i want", "i would", "ill", "i will", "maybe",
            "focus", "trying", "want to", "would like", "for now", "and then"
        ]
        if proseStarts.contains(where: { key.hasPrefix($0) }) {
            return true
        }
        return key.split(separator: " ").count > 5
    }

    private static func directAliasMatch(_ key: String, catalog: [Exercise]) -> Exercise? {
        let aliases = [
            "bench": "Bench Press",
            "bicep curl": "Dumbbell Curl",
            "biceps curl": "Dumbbell Curl",
            "curls": "Dumbbell Curl",
            "shoulder press": "Dumbbell Shoulder Press",
            "row": "Seated Cable Row",
            "lat pull down": "Lat Pulldown",
            "pulldown": "Lat Pulldown",
            "tricep pushdown": "Triceps Pushdown",
            "triceps push down": "Triceps Pushdown",
            "curl": "Dumbbell Curl"
        ]

        guard let target = aliases[key] else { return nil }
        return catalog.first { normalizedName($0.name) == normalizedName(target) }
    }

    private static func aliasExpanded(_ value: String) -> String {
        value
            .replacingOccurrences(of: "db", with: "dumbbell", options: .caseInsensitive)
            .replacingOccurrences(of: "bb", with: "barbell", options: .caseInsensitive)
            .replacingOccurrences(of: "pull down", with: "pulldown", options: .caseInsensitive)
    }

    private static func tokenSet(_ value: String) -> Set<String> {
        Set(value.split(separator: " ").map(String.init).filter { token in
            !["day", "workout", "exercise", "sets", "set", "reps", "rep", "hour", "hours"].contains(token)
                && Int(token) == nil
        })
    }

    private static func singularized(_ token: String) -> String {
        if token.count > 3, token.hasSuffix("s") {
            return String(token.dropLast())
        }
        return token
    }

    private static func preferredExerciseSort(_ lhs: Exercise, _ rhs: Exercise) -> Bool {
        let lhsIsEGYM = normalizedName(lhs.name).contains("egym")
        let rhsIsEGYM = normalizedName(rhs.name).contains("egym")
        if lhsIsEGYM != rhsIsEGYM {
            return !lhsIsEGYM
        }
        return lhs.name.count > rhs.name.count
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let rows = rows(in: width, subviews: subviews)
        return CGSize(width: width, height: rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = rows(in: bounds.width, subviews: subviews)
        var y = bounds.minY

        for row in rows {
            var x = bounds.minX
            for element in row.elements {
                element.subview.place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(element.size)
                )
                x += element.size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }

    private func rows(in width: CGFloat, subviews: Subviews) -> [FlowRow] {
        var rows: [FlowRow] = []
        var current = FlowRow()

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            let nextWidth = current.width == 0 ? size.width : current.width + spacing + size.width
            if nextWidth > width, !current.elements.isEmpty {
                rows.append(current)
                current = FlowRow()
            }
            current.append(subview: subview, size: size, spacing: spacing)
        }

        if !current.elements.isEmpty {
            rows.append(current)
        }

        return rows
    }

    private struct FlowRow {
        var elements: [(subview: LayoutSubview, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0

        mutating func append(subview: LayoutSubview, size: CGSize, spacing: CGFloat) {
            if !elements.isEmpty {
                width += spacing
            }
            elements.append((subview, size))
            width += size.width
            height = max(height, size.height)
        }
    }
}

private extension Array {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#Preview {
    OnboardingFlowView()
        .modelContainer(try! HarnessModelContainer.make(inMemory: true))
}

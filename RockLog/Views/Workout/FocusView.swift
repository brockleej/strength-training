//  Per-exercise logging screen: glass header, live HK card, title, history
//  strip, sets card, sticky steppers + Log set pill bar.

import SwiftUI
import SwiftData

struct FocusView: View {
    @Bindable var workoutVM: WorkoutViewModel
    let exercise: Exercise
    let liftIndex: Int      // 1-based position in the session list
    let totalLifts: Int
    var hasNext: Bool = false
    var hasPrevious: Bool = false
    var onNext: (() -> Void)? = nil
    var onPrevious: (() -> Void)? = nil
    /// Mark this lift done and jump to the next unfinished (nil = mark only).
    var onMarkDoneAndAdvance: (() -> Void)? = nil
    /// Circuit auto-advance. Previous and Next stay on the session-list rule.
    var onJumpTo: ((UUID) -> Void)? = nil
    /// The lift just marked Done from Focus. A banner offers a one-tap way back in.
    var justFinished: FinishedLift? = nil
    var onReopenFinished: (() -> Void)? = nil
    var onDismissFinished: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var focusVM: FocusViewModel?
    @State private var showEditExercise = false
    @State private var showRemoveConfirm = false
    @State private var showReplaceSheet = false
    @State private var historyExpanded = false
    /// Note field has the keyboard. Hide the log footer so Cancel/Save stay reachable.
    @State private var isNoteEditing = false
    /// Warm-up ramp chips sit behind "Warm-up ▸" on the info line.
    @State private var rampExpanded = false
    @AppStorage(MassUnitPreferences.key) private var massUnitRaw = MassUnit.pounds.rawValue
    /// One prior-session and machine-step lookup per change, not per read (speed pass).
    @State private var lookups = FocusLookupCache()

    private var cachedLookups: FocusLookupCache {
        lookups.refreshIfNeeded(workoutVM: workoutVM, exercise: exercise)
        return lookups
    }

    /// This lift's machine steps at the current gym (cached).
    private var stack: StackDefinition? {
        cachedLookups.stack
    }

    private var loggedSets: [SetRecord] {
        let _ = workoutVM.setMutationEpoch
        return (workoutVM.currentRecord(for: exercise)?.loggedSetsArray ?? [])
            .sorted { $0.setNumber < $1.setNumber }
    }

    private var loggedSetIDs: [UUID] {
        loggedSets.map(\.id)
    }

    private var plannedSetsForCard: [FocusSetsCard.PreviousSet] {
        let _ = workoutVM.setMutationEpoch
        return (workoutVM.plannedRecord(for: exercise)?.plannedSetsArray ?? [])
            .map {
                FocusSetsCard.PreviousSet(
                    weight: $0.weightLbs,
                    reps: $0.reps,
                    isWarmup: $0.isWarmup,
                    isEachSide: $0.isEachSide,
                    isAssisted: $0.isAssisted
                )
            }
    }

    /// Prior completed session for this lift (excludes the active session so
    /// History-edit mode doesn’t treat the workout you’re editing as “last time”).
    private var history: (record: ExerciseRecord?, usedHome: Bool) {
        cachedLookups.history
    }

    private var lastCompletedRecord: ExerciseRecord? {
        history.record
    }

    /// Last-session sets for inline comparison in FocusSetsCard.
    private var previousSetsForCard: [FocusSetsCard.PreviousSet] {
        guard let record = lastCompletedRecord else { return [] }
        return record.loggedSetsArray
            .sorted { $0.setNumber < $1.setNumber }
            .map {
                FocusSetsCard.PreviousSet(
                    weight: $0.weightLbs,
                    reps: $0.reps,
                    isWarmup: $0.isWarmup,
                    isEachSide: $0.isEachSide,
                    isAssisted: $0.isAssisted
                )
            }
    }

    private var previousDateLabel: String? {
        guard let date = lastCompletedRecord?.session?.date else { return nil }
        return PrevSessionsStripData.relativeLabel(for: date)
    }

    /// Older sessions (excluding the most recent) for the collapsible History strip.
    private var historyEntries: [PrevSessionsStripData.Entry] {
        lookups.historyEntries(workoutVM: workoutVM, exercise: exercise)
    }

    var body: some View {
        // The sets card is a List inside this scroll view. A List given an
        // unbounded height grows over the safe area and hides Log set from
        // accessibility. The log bar is a real sibling below the scroll view,
        // so it keeps a frame even when the list is on screen.
        VStack(spacing: 0) {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 56)   // glass-header clearance
                    justFinishedBanner
                    titleSection
                    // Sets first (with last-session inline) so logging doesn’t
                    // require scrolling past a huge “Last time” card.
                    setsSection
                    if !historyEntries.isEmpty {
                        historyDisclosure
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.uplift.bgElev)
            .scrollIndicators(.hidden)

            GlassHeader {
                // Wide phones get the full back label and chip; the SE drops
                // the elapsed time first, then the back label. Same controls.
                ViewThatFits(in: .horizontal) {
                    headerRow(compactBack: false, compactChip: false)
                    headerRow(compactBack: false, compactChip: true)
                    headerRow(compactBack: true, compactChip: true)
                }
            }

            prBannerOverlay
        }
        focusFooter
        }
        .background(Color.uplift.bgElev)
        .navigationBarHidden(true)
        .onAppear {
            if focusVM == nil {
                focusVM = makeFocusVM()
            }
            workoutVM.resumeCircuitBreakIfNeeded(for: exercise)
            if !loggedSets.isEmpty, showsSwipeHint {
                SwipeHintPolicy.note(session: workoutVM.activeSession?.id.uuidString)
            }
        }
        .onChange(of: workoutVM.selectedMode) {
            let opening = currentPrefill()
            focusVM?.apply(prefill: opening.0, openingLine: opening.1)
        }
        .onChange(of: massUnitRaw) { old, new in
            let from = MassUnit(rawValue: old) ?? .pounds
            let to = MassUnit(rawValue: new) ?? .pounds
            focusVM?.adoptUnit(to, from: from)
            focusVM?.adoptMachineStep(machineStepForStepper)
        }
        .onChange(of: exercise.id) { _, _ in
            focusVM = makeFocusVM()
            historyExpanded = false
            isNoteEditing = false
        }
        .onChange(of: loggedSets.isEmpty) { _, empty in
            // The hint appears with the first logged set; count this workout then.
            if !empty, showsSwipeHint {
                SwipeHintPolicy.note(session: workoutVM.activeSession?.id.uuidString)
            }
        }
        .onChange(of: loggedSetIDs) { _, ids in
            // Only build a prefill when the set being edited is gone. Every Log set
            // changes these ids, and commitSet already applied a fresh prefill.
            guard let editing = focusVM?.editingSetID, !ids.contains(editing) else { return }
            focusVM?.clearEditIfSetNoLongerListed(ids, restore: currentPrefill().0)
        }
        .sheet(isPresented: $showEditExercise) {
            EditExerciseView(
                exercise: exercise,
                focusDay: workoutVM.activeSession?.day
            )
        }
        .sheet(isPresented: $showReplaceSheet) {
            AddExerciseSheet(
                currentDayType: workoutVM.activeSession?.day
                    ?? DayTypeRegistry.shared.defaultSelection,
                excludedIDs: Set([exercise.id]),
                onPick: { newExercise, _ in
                    workoutVM.replaceExerciseInSession(removing: exercise, with: newExercise)
                    dismiss()
                },
                onCreated: { newExercise in
                    workoutVM.replaceExerciseInSession(removing: exercise, with: newExercise)
                    dismiss()
                }
            )
        }
        .confirmationDialog(
            "Remove \(exercise.name)?",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button(ListMutationCopy.removeFromWorkout, role: .destructive) {
                workoutVM.removeExerciseFromSession(exercise)
                dismiss()
            }
            if let day = workoutVM.activeSession?.day, !day.includesAllExercises {
                Button(ListMutationCopy.removeFromDay(day.rawValue), role: .destructive) {
                    workoutVM.removeExerciseFromDayPlan(exercise, day: day)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This workout only hides it today. Remove from the day to drop it from the plan. Sets logged this session will be deleted.")
        }
    }

    @ViewBuilder
    private var focusFooter: some View {
        if workoutVM.pendingSetUndo != nil || (!isNoteEditing && focusVM != nil) {
            VStack(spacing: 8) {
                if workoutVM.pendingSetUndo != nil {
                    setDeletedToast
                }
                if !isNoteEditing, let focusVM {
                    VStack(spacing: 12) {
                        circuitStrip
                        stepperFooter(focusVM)
                        infoLine(focusVM)
                        if rampExpanded {
                            warmupRampRow(focusVM)
                        }
                        carryUndoLine
                        actionBar(focusVM)
                    }
                }
            }
            .padding(.top, 8)
            .background {
                Color.uplift.bgElev
                    .ignoresSafeArea(edges: .bottom)
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var setDeletedToast: some View {
        HStack(spacing: 12) {
            Text("Set deleted")
                .font(.uplift.text(15, weight: .semibold))
                .foregroundStyle(Color.uplift.fg)
            Spacer(minLength: 8)
            Button("Undo") {
                workoutVM.undoDeletedSet()
            }
            .font(.uplift.text(15, weight: .bold))
            .foregroundStyle(Color.uplift.accent)
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityIdentifier(AccessibilityID.setUndo)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.uplift.surface1)
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Sections

    @ViewBuilder
    private var setsSection: some View {
        let prev = previousSetsForCard
        let planned = plannedSetsForCard
        VStack(alignment: .leading, spacing: 6) {
            // The set progress cue shares the heading line inside the scroll
            // view. In the pinned footer it added height and pushed the newest
            // set row behind the steppers on a 6.3in phone.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(setsHeading(hasLast: !prev.isEmpty, hasPlan: !planned.isEmpty))
                    .textCase(.uppercase)
                    .font(.uplift.text(11, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(Color.uplift.fgDim)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let focusVM, !isNoteEditing {
                    setProgressRow(focusVM)
                }
            }
            .padding(.horizontal, 20)

            if let focusVM {
                configuredSetsCard(focusVM, previous: prev, planned: planned)
                    .padding(.horizontal, 20)
            } else {
                FocusSetsCard(
                    sets: loggedSets,
                    previousSets: prev,
                    previousDateLabel: previousDateLabel,
                    plannedSets: planned,
                    onDelete: { set in
                        withAnimation(.easeInOut(duration: 0.2)) {
                            workoutVM.deleteSet(set, from: exercise)
                        }
                    }
                )
                .padding(.horizontal, 20)
            }
        }
        .padding(.bottom, 8)
    }

    private func configuredSetsCard(
        _ focusVM: FocusViewModel,
        previous: [FocusSetsCard.PreviousSet],
        planned: [FocusSetsCard.PreviousSet]
    ) -> some View {
        let card = FocusSetsCard(
            sets: loggedSets,
            previousSets: previous,
            previousDateLabel: previousDateLabel,
            plannedSets: planned,
            selectedSetID: focusVM.editingSetID,
            onSelect: { set in
                focusVM.enterEdit(set: set)
            },
            onDelete: { set in
                withAnimation(.easeInOut(duration: 0.2)) {
                    focusVM.clearEditIfMatching(set, restore: currentPrefill().0)
                    workoutVM.deleteSet(set, from: exercise)
                }
            },
            onSelectPrevious: { prev in
                loadSnapshot(prev)
            },
            onSelectPlanned: { planned in
                loadSnapshot(planned)
            },
            showsSwipeHint: showsSwipeHint
        )
        return card
    }

    /// Back · ‹ 3 / 8 › · heart rate · •••  (Nov 29: Prev/Next and the
    /// HealthKit card moved up here from the title row and the scroll area).
    private func headerRow(compactBack: Bool, compactChip: Bool) -> some View {
        HStack(spacing: 8) {
            // Hierarchy: Workout (list) → this exercise. Label the parent, not the leaf.
            Button {
                dismiss()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                    if !compactBack {
                        Text("Workout")
                            .font(.uplift.text(14, weight: .semibold))
                    }
                }
                .foregroundStyle(Color.uplift.fg)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(Color.uplift.surface1))
            }
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityIdentifier(AccessibilityID.focusBack)
            .accessibilityLabel("Back to workout")
            .accessibilityHint("Return to the workout exercise list to finish or change lifts")

            Spacer(minLength: 4)
            liftNavigator
            Spacer(minLength: 4)
            if !workoutVM.isRevisitingSavedSession {
                LiveHealthKitChip(service: workoutVM.healthKitService, compact: compactChip)
            }
            overflowMenu
        }
    }

    private var liftNavigator: some View {
        HStack(spacing: 2) {
            if hasPrevious {
                Button {
                    onPrevious?()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.uplift.fgMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.focusPrevious)
                .accessibilityLabel("Previous exercise")
            }
            Text("\(liftIndex) / \(totalLifts)")
                .font(.uplift.mono(12, weight: .semibold))
                .foregroundStyle(Color.uplift.fgMuted)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("Lift \(liftIndex) of \(totalLifts)")
                .accessibilityIdentifier(AccessibilityID.focusLiftPosition)
            if hasNext {
                Button {
                    onNext?()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.uplift.onAccent)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.uplift.accent))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.focusNext)
                .accessibilityLabel("Next unfinished exercise")
            }
        }
    }

    /// First few workouts only (Nov 29). Counted when the hint is first shown.
    private var showsSwipeHint: Bool {
        SwipeHintPolicy.shows(seen: SwipeHintPolicy.seen(), session: workoutVM.activeSession?.id.uuidString)
    }

    private var storedNote: String {
        exercise.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Capsule()
                    .fill(exercise.day.upliftInk)
                    .frame(width: 4, height: 16)
                Text(exercise.isUnassigned
                     ? "Library"
                     : exercise.dayTypeNames.joined(separator: " · "))
                    .textCase(.uppercase)
                    .font(.uplift.text(11, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(exercise.day.upliftInk)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(exercise.name)
                    .font(.uplift.display(30, weight: .bold))
                    .kerning(-0.7)
                    .foregroundStyle(Color.uplift.fg)
                    .lineLimit(2)
                if !isNoteEditing {
                    Button {
                        isNoteEditing = true
                    } label: {
                        Image(systemName: storedNote.isEmpty ? "note.text.badge.plus" : "note.text")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(storedNote.isEmpty ? Color.uplift.fgDim : Color.uplift.fgMuted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(AccessibilityID.focusNoteButton)
                    .accessibilityLabel(storedNote.isEmpty ? "Add a note" : "Edit note")
                    .accessibilityHint("Describe difficulty, next time, or a modification")
                }
                Spacer(minLength: 0)
            }
            if !storedNote.isEmpty && !isNoteEditing {
                Button {
                    isNoteEditing = true
                } label: {
                    Text(storedNote)
                        .font(.uplift.text(13, weight: .medium))
                        .foregroundStyle(Color.uplift.fgMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.focusNoteLine)
                .accessibilityLabel("Exercise note: \(storedNote)")
                .accessibilityHint("Edit the note")
            }
            ExerciseNoteCard(exercise: exercise, isEditing: $isNoteEditing, onSave: { text in
                workoutVM.saveExerciseNote(text, for: exercise)
            }, hidesWhenIdle: true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var overflowMenu: some View {
        Menu {
            let _ = workoutVM.restTimerPreferenceEpoch
            Button {
                workoutVM.presentSessionReorder = true
            } label: {
                Label("Reorder today's list", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityIdentifier(AccessibilityID.workoutReorder)
            if let info = workoutVM.circuitRoundMembers(for: exercise) {
                Button {
                    workoutVM.endCircuitEarly(group: info.group)
                    dismiss()
                } label: {
                    Label("End circuit early", systemImage: "stop.circle")
                }
                .accessibilityIdentifier(AccessibilityID.focusCircuitEndEarlyMenu)
            }
            Button {
                showEditExercise = true
            } label: {
                Label("Edit exercise", systemImage: "pencil")
            }
            Button {
                showReplaceSheet = true
            } label: {
                Label(ListMutationCopy.replaceInWorkout, systemImage: "arrow.triangle.swap")
            }
            Button {
                workoutVM.selectedMode = workoutVM.selectedMode == .highWeightLowReps
                    ? .lowWeightHighReps
                    : .highWeightLowReps
            } label: {
                let next = workoutVM.selectedMode == .highWeightLowReps ? "Endurance" : "Strength"
                Label("Switch to \(next) mode", systemImage: "arrow.triangle.2.circlepath")
            }
            // Moved here from the footer (Nov 29): load type, plus the Assist and
            // Sides switches on lifts that don't show those chips.
            Menu {
                ForEach(LoadMode.allCases, id: \.self) { mode in
                    Button {
                        exercise.loadMode = mode
                        ModelSave.logged(workoutVM.modelContext, action: "FocusView")
                    } label: {
                        if exercise.loadMode == mode {
                            Label(mode.menuLabel, systemImage: "checkmark")
                        } else {
                            Text(mode.menuLabel)
                        }
                    }
                }
            } label: {
                Label("Load type: \(exercise.loadMode.title)", systemImage: "scalemass")
            }
            .accessibilityIdentifier(AccessibilityID.focusLoadMode)
            if let focusVM, !showsAssistChip(focusVM) {
                Button {
                    toggleAssist(focusVM)
                } label: {
                    Label(focusVM.isAssisted ? "Assist: on" : "Assist (machine helps)", systemImage: "arrow.down.to.line")
                }
                .accessibilityIdentifier(AccessibilityID.focusMenuAssist)
            }
            if let focusVM, !showsSidesChip(focusVM) {
                Button {
                    focusVM.isEachSide.toggle()
                } label: {
                    Label(focusVM.isEachSide ? "Each side: on" : "Each side (left + right)", systemImage: "arrow.left.and.right")
                }
                .accessibilityIdentifier(AccessibilityID.focusMenuSides)
            }
            Button {
                workoutVM.setRestTimerEnabled(!workoutVM.isRestTimerEnabled(for: exercise), for: exercise)
            } label: {
                Label(workoutVM.isRestTimerEnabled(for: exercise) ? "Auto-rest for this lift: on" : "Auto-rest for this lift: off",
                      systemImage: "timer")
            }
            .accessibilityIdentifier(AccessibilityID.focusMenuRest)
            Button(role: .destructive) {
                showRemoveConfirm = true
            } label: {
                Label(ListMutationCopy.removeFromWorkout, systemImage: "minus.circle")
            }
        } label: {
            // Matches CircleButton visuals; Menu owns the tap.
            ZStack {
                Circle().fill(Color.uplift.surface1)
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
            }
            .frame(width: 44, height: 44)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("More options")
    }

    private func makeFocusVM() -> FocusViewModel {
        // Prefill already sets isAssisted when assistance is preferred; no second flip.
        let opening = currentPrefill()
        let model = FocusViewModel(prefill: opening.0)
        model.openingLineText = opening.1
        model.adoptMachineStep(machineStepForStepper)
        return model
    }

    /// Assist shows only on lifts that use it (Nov 29); otherwise it lives in •••.
    private func showsAssistChip(_ focusVM: FocusViewModel) -> Bool {
        FocusChipPolicy.showsAssist(
            loadMode: exercise.loadMode,
            isAssistedNow: focusVM.isAssisted,
            prefersAssist: ExerciseAssistPreferences.prefersAssist(for: exercise.id),
            historyHasAssist: lastCompletedRecord?.loggedSetsArray.contains { $0.isAssisted } == true
        )
    }

    /// Sides shows only on lifts logged per side; otherwise it lives in •••.
    private func showsSidesChip(_ focusVM: FocusViewModel) -> Bool {
        FocusChipPolicy.showsSides(
            isEachSideNow: focusVM.isEachSide,
            historyHasEachSide: lastCompletedRecord?.loggedSetsArray.contains { $0.isEachSide } == true,
            planHasEachSide: plannedSetsForCard.contains { $0.isEachSide },
            loggedHasEachSide: loggedSets.contains { $0.isEachSide }
        )
    }

    private func toggleAssist(_ focusVM: FocusViewModel) {
        focusVM.isAssisted.toggle()
        ExerciseAssistPreferences.setPrefersAssist(focusVM.isAssisted, for: exercise.id)
        focusVM.userEdited()
    }

    private func stepperFooter(_ focusVM: FocusViewModel) -> some View {
        @Bindable var vm = focusVM
        let showAssist = showsAssistChip(focusVM)
        let showSides = showsSidesChip(focusVM)
        let unit = MassUnitPreferences.unit
        return HStack(spacing: 10) {
            UpliftStepper(
                label: vm.isAssisted ? "Assist" : "Weight",
                unit: unit.rawValue,
                value: $vm.weight, step: focusVM.weightStep, range: 0...1000,
                targetDelta: vm.isAssisted ? nil : focusVM.weightDelta,
                onUserEdit: { focusVM.userEdited() },
                onStepHintTap: { focusVM.cycleWeightStep() },
                flagTitle: showAssist ? "Assist" : nil,
                flagIsOn: vm.isAssisted,
                onFlagTap: { toggleAssist(focusVM) },
                flagAccessibilityHint: "Assisted bodyweight lift. Enter machine assistance; tonnage uses body weight minus assist.",
                flagIdentifier: AccessibilityID.focusAssist,
                stepMenu: { AnyView(stepMenuContent(focusVM)) },
                stepMenuLabel: "± \(StepperLogic.format(focusVM.weightStep)) \(unit.rawValue)",
                stepMenuAccessibilityLabel: "Weight step \(StepperLogic.format(focusVM.weightStep)) \(unit.rawValue). \(machineStepsPillText). Opens step size and machine steps",
                stepMenuIdentifier: AccessibilityID.stackOverride,
                icon: "scalemass.fill",
                iconTint: .uplift.weightTint
            )
            UpliftStepper(
                label: "Reps",
                value: $vm.reps, step: 1, range: 1...100,
                targetDelta: focusVM.repsDelta,
                onUserEdit: { focusVM.userEdited() },
                flagTitle: showSides ? "Sides" : nil,
                flagIsOn: vm.isEachSide,
                onFlagTap: { vm.isEachSide.toggle() },
                flagAccessibilityHint: "Marks reps as left and right — volume counts both sides",
                flagIdentifier: AccessibilityID.focusSides,
                icon: "repeat", iconTint: .uplift.fgMuted
            )
        }
        .padding(.horizontal, 12)
    }

    /// Behind the Weight step hint: the +/− step and this machine's weight jumps
    /// (the machine-steps pill moved here from the footer, Nov 29).
    @ViewBuilder
    private func stepMenuContent(_ focusVM: FocusViewModel) -> some View {
        let unit = MassUnitPreferences.unit
        let cycle = focusVM.stepCycle
        if cycle.count > 1 {
            let nextStep = cycle[((cycle.firstIndex(of: focusVM.weightStep) ?? -1) + 1) % cycle.count]
            Button {
                focusVM.cycleWeightStep()
            } label: {
                Label("+/− by \(StepperLogic.format(nextStep)) \(unit.rawValue) (now \(StepperLogic.format(focusVM.weightStep)))", systemImage: "plusminus")
            }
        }
        Section("Weight jumps on this machine") {
            ForEach(MachineSteps.options(for: unit), id: \.self) { step in
                Button(MachineSteps.optionLabel(step, unit: unit)) {
                    chooseMachineStep(step)
                }
            }
        }
        Button("No machine steps") { chooseMachineStep(nil) }
        Button("Forget learned steps") {
            workoutVM.clearLearnedStack(exercise: exercise)
            focusVM.adoptMachineStep(machineStepForStepper)
        }
    }

    /// Only for a lift in a circuit: a round pill and a strip of the circuit's lifts.
    /// Everything else on the screen is the same as a standalone lift.
    @ViewBuilder
    private var circuitStrip: some View {
        let _ = workoutVM.setMutationEpoch
        if let info = workoutVM.circuitRoundMembers(for: exercise) {
            let round = CircuitRounds.currentRound(info.members)
            let total = CircuitRounds.totalRounds(info.members)
            let done = CircuitRounds.doneThisRound(info.members)
            let letter = workoutVM.circuitLetter(for: info.group)
            let names = Dictionary(
                (workoutVM.activeSession?.exerciseRecordsArray ?? []).compactMap { r in r.exercise.map { ($0.id, $0.name) } },
                uniquingKeysWith: { a, _ in a }
            )
            let roundBreak = workoutVM.isResting ? workoutVM.circuitBreak.flatMap { $0.group == info.group ? $0 : nil } : nil
            VStack(alignment: .leading, spacing: 6) {
                if let roundBreak {
                    // Round-complete rest (mockup f.html, screen 3). The countdown, ±15 and Skip
                    // are the normal rest card below, with the same End alert.
                    Text("Circuit \(letter) · Round \(roundBreak.completedRound) of \(roundBreak.totalRounds) complete")
                        .font(.uplift.text(12, weight: .semibold))
                        .foregroundStyle(Color.uplift.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.uplift.accent.opacity(0.16)))
                        .accessibilityIdentifier(AccessibilityID.focusCircuitBreak)
                } else {
                Text("Circuit \(letter) · Round \(round) of \(total)")
                    .font(.uplift.text(12, weight: .semibold))
                    .foregroundStyle(Color.uplift.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.uplift.accent.opacity(0.16)))
                    .accessibilityIdentifier(AccessibilityID.focusCircuitRound)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(info.members, id: \.exerciseID) { member in
                            let isCurrent = member.exerciseID == exercise.id
                            Button {
                                if !isCurrent { onJumpTo?(member.exerciseID) }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: done.contains(member.exerciseID) ? "checkmark" : (isCurrent ? "circle.fill" : "circle"))
                                        .font(.system(size: 9, weight: .bold))
                                    Text(names[member.exerciseID] ?? "Lift")
                                        .lineLimit(1)
                                }
                                .font(.uplift.text(12, weight: .semibold))
                                .foregroundStyle(isCurrent ? Color.uplift.onAccent : Color.uplift.fgMuted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(isCurrent ? Color.uplift.accent : Color.uplift.surface1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(AccessibilityID.focusCircuitLift(names[member.exerciseID] ?? ""))
                        }
                    }
                }
                if let roundBreak {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Up next: Round \(roundBreak.completedRound + 1) · \(roundBreak.nextExerciseID.flatMap { names[$0] } ?? "next lift")")
                            .font(.uplift.text(12, weight: .medium))
                            .foregroundStyle(Color.uplift.fgMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier(AccessibilityID.focusCircuitUpNext)
                        Spacer(minLength: 4)
                        Button("End circuit early") {
                            workoutVM.endCircuitEarly(group: info.group)
                            dismiss()
                        }
                        .font(.uplift.text(13, weight: .semibold))
                        .foregroundStyle(Color.uplift.fg)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier(AccessibilityID.focusCircuitEndEarly)
                        .accessibilityHint("Marks this circuit's lifts done and goes back to the list")
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "Set 2 of 4 · 2 more below" so he knows more rows are further down the list.
    private func setProgressRow(_ focusVM: FocusViewModel) -> some View {
        let editingNumber = focusVM.editingSetID.flatMap { id in loggedSets.first { $0.id == id }?.setNumber }
        let text = SetProgressLabel.text(
            loggedCount: loggedSets.count,
            plannedCount: plannedSetsForCard.count,
            editingSetNumber: editingNumber
        )
        return HStack(spacing: 6) {
            Text(text)
                .font(.uplift.text(12, weight: .semibold))
                .foregroundStyle(Color.uplift.fgMuted)
            if text.contains("more below") {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.uplift.fgMuted)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.focusSetProgress)
    }

    private func comparisonText(_ text: String) -> some View {
        Text(text)
            .font(.uplift.text(12, weight: .medium))
            .foregroundStyle(Color.uplift.fgMuted)
            .accessibilityIdentifier(AccessibilityID.focusComparison)
    }

    /// Ramp chips for the first set of a lift that wants them (behind "Warm-up ▸").
    private func warmupRamp(_ focusVM: FocusViewModel) -> [WeightReps] {
        guard exercise.suggestWarmupRamp, loggedSets.isEmpty else { return [] }
        let working = MassMath.storedPounds(fromEntered: focusVM.offeredWeight, unit: MassUnitPreferences.unit)
        return WarmupPolicy.ramp(workingWeight: working, stack: stack)
    }

    /// Last time · plates · Warm-up ▸ on one line (Nov 29: three rows merged).
    private func infoLine(_ focusVM: FocusViewModel) -> some View {
        let showsPlates = PlateLinePolicy.shows(
            isAssisted: focusVM.isAssisted,
            loadMode: exercise.loadMode,
            stack: stack
        )
        let hasRamp = !warmupRamp(focusVM).isEmpty
        let comparison = focusVM.openingLineText
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            // One line when it fits; on a narrow phone the plates drop under it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if !comparison.isEmpty {
                        comparisonText(comparison).fixedSize()
                    }
                    if showsPlates {
                        if !comparison.isEmpty {
                            Text("·")
                                .font(.uplift.text(12, weight: .medium))
                                .foregroundStyle(Color.uplift.fgDim)
                                .accessibilityHidden(true)
                        }
                        // Its own view: only this line redraws on each stepper tap (speed pass).
                        FocusPlateReadout(focusVM: focusVM).fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    if !comparison.isEmpty {
                        comparisonText(comparison)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if showsPlates {
                        FocusPlateReadout(focusVM: focusVM)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
            Spacer(minLength: 0)
            if hasRamp {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { rampExpanded.toggle() }
                } label: {
                    HStack(spacing: 2) {
                        Text("Warm-up")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(rampExpanded ? 90 : 0))
                    }
                    .font(.uplift.text(12, weight: .semibold))
                    .foregroundStyle(Color.uplift.customBadge)
                    .fixedSize()
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.focusWarmupRampToggle)
                .accessibilityLabel(rampExpanded ? "Hide warm-up sets" : "Show warm-up sets")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
    }

    private func actionBar(_ focusVM: FocusViewModel) -> some View {
        @Bindable var vm = focusVM

        return VStack(spacing: 12) {
            if workoutVM.isResting {
                restBar()
            }

            // Warm + Log / Update + Done (Done matches Warm size, far right)
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        vm.isWarmup.toggle()
                    } label: {
                        // Icon only since Nov 29; VoiceOver still says Warm-up on/off.
                        Image(systemName: vm.isWarmup ? "flame.fill" : "flame")
                            .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(vm.isWarmup ? Color.uplift.customBadge : Color.uplift.fgMuted)
                        .frame(minWidth: 20)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 14)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(vm.isWarmup ? Color.uplift.customBadge.opacity(0.16) : Color.uplift.surface1)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    vm.isWarmup ? Color.uplift.customBadge.opacity(0.45) : Color.uplift.hairline,
                                    lineWidth: 1
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityIdentifier(AccessibilityID.focusWarmup)
                    .accessibilityLabel(vm.isWarmup ? "Warm-up on" : "Warm-up off")
                    .accessibilityAddTraits(vm.isWarmup ? [.isSelected] : [])

                    Button {
                        commitSet(focusVM)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: focusVM.isEditingSet ? "pencil.circle.fill" : "checkmark")
                                .font(.system(size: 16, weight: .semibold))
                            Text(focusVM.isEditingSet ? "Update set" : "Log set")
                                .font(.uplift.text(15, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            (focusVM.isEditingSet ? Color.uplift.accentDeep : Color.uplift.accent),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                        )
                        .foregroundStyle(Color.uplift.onAccent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(
                        FocusLogControl.identifier(isEditing: focusVM.isEditingSet)
                    )
                    .layoutPriority(1)

                    if !workoutVM.isResting {
                        restPill()
                    }

                    doneWithLiftButton
                }

                if focusVM.isEditingSet {
                    Button {
                        let opening = currentPrefill()
                        focusVM.openingLineText = opening.1
                        focusVM.cancelEdit(restore: opening.0)
                    } label: {
                        Text("Cancel edit")
                            .font(.uplift.text(13, weight: .semibold))
                            .foregroundStyle(Color.uplift.fgMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(AccessibilityID.focusCancelEdit)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 12)
    }

    /// New-PR banner under the glass header. Hides itself after a few seconds.
    @ViewBuilder
    private var prBannerOverlay: some View {
        if let celebration = workoutVM.pendingCelebration {
            PRBanner(context: celebration) {
                withAnimation(.easeOut(duration: 0.2)) { workoutVM.pendingCelebration = nil }
            }
            .padding(.horizontal, 16)
            .padding(.top, 60)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: celebration.id) {
                try? await Task.sleep(for: .seconds(PRBannerCopy.visibleSeconds))
                guard workoutVM.pendingCelebration?.id == celebration.id else { return }
                withAnimation(.easeOut(duration: 0.2)) { workoutVM.pendingCelebration = nil }
            }
        }
    }

    /// Shown on the next lift after Done. "Edit sets" goes back to the finished lift,
    /// where any set can be tapped to edit or swiped to delete.
    @ViewBuilder
    private var justFinishedBanner: some View {
        if let justFinished, justFinished.id != exercise.id {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.uplift.up)
                    .accessibilityHidden(true)
                Text("\(justFinished.name) done")
                    .font(.uplift.text(13, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Button {
                    onReopenFinished?()
                } label: {
                    Text("Edit sets")
                        .font(.uplift.text(13, weight: .semibold))
                        .foregroundStyle(Color.uplift.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.uplift.accent.opacity(0.16)))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier(AccessibilityID.focusReopenFinished)
                .accessibilityLabel("Edit sets for \(justFinished.name)")
                .accessibilityHint("Goes back to the lift you just finished so you can edit or delete a set")
                Button {
                    onDismissFinished?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.uplift.fgMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(AccessibilityID.focusReopenDismiss)
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.uplift.surface1)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    /// Compact like Warm; far right of the log row. Explicit finish, not set-count.
    private var doneWithLiftButton: some View {
        let done = workoutVM.isExerciseDone(for: exercise)
        return Button {
            if done {
                workoutVM.markExerciseNotDone(exercise)
            } else if let onMarkDoneAndAdvance {
                onMarkDoneAndAdvance()
            } else {
                workoutVM.markExerciseDone(exercise)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: done ? "arrow.uturn.backward" : "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text(done ? "Resume" : "Done")
                    .font(.uplift.text(14, weight: .semibold))
            }
            .foregroundStyle(done ? Color.uplift.fgMuted : Color.uplift.up)
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(done ? Color.uplift.surface1 : Color.uplift.up.opacity(0.14))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        done ? Color.uplift.hairline : Color.uplift.up.opacity(0.35),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityIdentifier(AccessibilityID.focusDone)
        .accessibilityLabel(done ? "Resume this lift" : "Done with this lift")
        .accessibilityHint(
            done
                ? "Marks the lift not done so you can log more sets"
                : "Marks this lift finished and moves to the next unfinished lift"
        )
    }

    /// Idle rest (Nov 29): a small pill next to Log set. Tap starts a rest;
    /// press and hold for auto-rest on/off for this lift. Starting a rest never
    /// changes the auto-rest setting.
    private func restPill() -> some View {
        let wvm = workoutVM
        let _ = wvm.restTimerPreferenceEpoch
        let timerOn = wvm.isRestTimerEnabled(for: exercise)
        let seconds = Double(wvm.restSeconds(for: exercise))
        return Menu {
            Button {
                wvm.startRest(exercise: exercise)
            } label: {
                Label("Start \(timeString(from: seconds)) rest", systemImage: "timer")
            }
            Button {
                wvm.setRestTimerEnabled(!timerOn, for: exercise)
            } label: {
                Label(timerOn ? "Turn off auto-rest for this lift" : "Turn on auto-rest for this lift",
                      systemImage: timerOn ? "timer.circle" : "timer.circle.fill")
            }
            .accessibilityIdentifier(AccessibilityID.restToggle)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: timerOn ? "timer" : "timer.circle")
                    .font(.system(size: 14, weight: .semibold))
                Text(timerOn ? timeString(from: seconds) : "Off")
                    .font(.uplift.mono(13, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(timerOn ? Color.uplift.fg : Color.uplift.fgDim)
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.uplift.surface1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.uplift.hairline, lineWidth: 1)
            }
        } primaryAction: {
            wvm.startRest(exercise: exercise)
        }
        .fixedSize()
        .accessibilityIdentifier(AccessibilityID.restStart)
        .accessibilityLabel(timerOn
            ? "Rest \(timeString(from: seconds)). Auto-rest on for this lift"
            : "Rest. Auto-rest off for this lift")
        .accessibilityHint("Starts a rest countdown. Press and hold to turn auto-rest on or off for this lift.")
    }

    /// While resting: the countdown with −15, +15 and Skip. None of these turn
    /// auto-rest off for the lift.
    private func restBar() -> some View {
        let wvm = workoutVM
        let _ = wvm.restTimerPreferenceEpoch
        let timerOn = wvm.isRestTimerEnabled(for: exercise)
        return HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.uplift.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if wvm.circuitBreak != nil {
                    Text("Rest after round \(wvm.circuitBreak?.completedRound ?? 1)")
                        .font(.uplift.text(10, weight: .semibold))
                        .tracking(0.3)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.uplift.fgMuted)
                        .lineLimit(1)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(timeString(from: max(0, wvm.restEndDate?.timeIntervalSince(context.date) ?? 0)))
                        .font(.uplift.mono(22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.uplift.fg)
                        .contentTransition(.numericText())
                }
                .accessibilityLabel(restAccessibilityLabel(timerOn: timerOn))
            }
            Spacer(minLength: 4)
            restControlChip("−15") {
                wvm.addRestTime(-15)
            }
            .accessibilityIdentifier(AccessibilityID.restMinus)
            .accessibilityLabel("Subtract 15 seconds")

            restControlChip("+15") {
                wvm.addRestTime(15)
            }
            .accessibilityIdentifier(AccessibilityID.restPlus)
            .accessibilityLabel("Add 15 seconds")

            restControlChip("Skip", muted: true) {
                wvm.skipRest()
            }
            .accessibilityIdentifier(AccessibilityID.restSkip)
            .accessibilityLabel("Skip rest")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.accent.opacity(0.14))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.uplift.accent.opacity(0.35), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.restBar)
        .padding(.horizontal, 16)
    }

    private func restControlChip(_ title: String, muted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.uplift.text(13, weight: .semibold))
                .foregroundStyle(muted ? Color.uplift.fgMuted : Color.uplift.fg)
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.uplift.bgElev.opacity(0.7)))
                .overlay {
                    Capsule().strokeBorder(Color.uplift.hairline.opacity(0.8), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func restAccessibilityLabel(timerOn: Bool) -> String {
        if workoutVM.isResting {
            return "Resting, \(timeString(from: workoutVM.remainingRestSeconds)) remaining. Auto-rest for this lift is \(timerOn ? "on" : "off")."
        }
        if timerOn {
            return "Auto-rest on for this lift, \(timeString(from: Double(workoutVM.restSeconds(for: exercise)))). Tap to turn off auto-rest."
        }
        return "Auto-rest off for this lift. Tap to turn on, or use Start for a manual rest."
    }

    private func timeString(from seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    // MARK: - Actions

    private func setsHeading(hasLast: Bool, hasPlan: Bool) -> String {
        if hasPlan { return "Sets · last · plan · actual" }
        if hasLast { return "Sets · last vs this" }
        return "This session"
    }

    private func loadSnapshot(_ snapshot: FocusSetsCard.PreviousSet) {
        focusVM?.loadFromHistory(
            weight: snapshot.weight,
            reps: snapshot.reps,
            isWarmup: snapshot.isWarmup,
            isEachSide: snapshot.isEachSide,
            isAssisted: snapshot.isAssisted
        )
    }

    private func currentPrefill() -> (FocusTargetLogic.Prefill, String) {
        let sessionLast: FocusTargetLogic.SessionLastSet? = {
            guard let last = loggedSets.last else { return nil }
            return FocusTargetLogic.sessionSet(from: last)
        }()
        let nextSetNumber = loggedSets.count + 1
        let plannedForNext: FocusTargetLogic.SessionLastSet? = {
            guard nextSetNumber >= 1, nextSetNumber <= plannedSetsForCard.count else { return nil }
            let p = plannedSetsForCard[nextSetNumber - 1]
            return FocusTargetLogic.SessionLastSet(
                weight: p.weight,
                reps: p.reps,
                isWarmup: p.isWarmup,
                isEachSide: p.isEachSide,
                isAssisted: p.isAssisted
            )
        }()
        let historicalOnly = FocusTargetLogic.historicalSet(
            fromPriorSets: lastCompletedRecord?.loggedSetsArray ?? [],
            nextSetNumber: nextSetNumber
        )
        let mode = FixedSettings.setPrefillMode
        let preferAssist = plannedForNext?.isAssisted == true
            || historicalOnly?.isAssisted == true
            || sessionLast?.isAssisted == true
            || (sessionLast == nil && historicalOnly == nil && (
                lastCompletedRecord?.loggedSetsArray.contains(where: { $0.isAssisted && !$0.isWarmup }) == true
                || ExerciseAssistPreferences.prefersAssist(for: exercise.id)
                || exercise.loadMode == .assist
            ))
        let body = workoutVM.bodyWeightPoundsForLogging()
        // One progression pass per prefill (it was computed twice).
        let suggestion = workoutVM.suggestion(for: exercise, mode: workoutVM.selectedMode)
        let legacy = FocusTargetLogic.prefill(
            suggestion: suggestion,
            recent: workoutVM.recentAverage(for: exercise, mode: workoutVM.selectedMode),
            lastBest: lastSessionBestSet(),
            sessionLast: nil,
            historicalSet: nil,
            prefillMode: mode,
            preferAssistance: preferAssist,
            bodyWeightLbs: body
        )
        let stack = self.stack
        let asEntered: (Double) -> Double = { effective in
            guard preferAssist else { return effective }
            return LoadMath.entered(fromEffective: effective, mode: .assist, bodyWeight: body)
        }
        let suggestionPair = suggestion.map {
            WeightReps(weight: asEntered($0.targetWeight), reps: $0.targetReps)
        }
        let resolved = StartingWeight.resolve(StartingWeight.Input(
            setNumber: nextSetNumber,
            loggedCount: loggedSets.count,
            plan: plannedForNext.map { WeightReps(weight: $0.weight, reps: $0.reps, isWarmup: $0.isWarmup) },
            lastTimeSameSet: historicalOnly.map { WeightReps(weight: $0.weight, reps: $0.reps) },
            lastTimeBest: lastSessionBestSet().map { WeightReps(weight: asEntered($0.weight), reps: $0.reps) },
            suggestion: suggestionPair,
            sessionLast: sessionLast.map { WeightReps(weight: $0.weight, reps: $0.reps) },
            repeatLastSet: mode == .repeatLast,
            starting: FixedSettings.startingWeight,
            stack: stack,
            lastAtHome: history.usedHome
        ))
        var weight = resolved.weight
        var reps = resolved.reps
        if let carried = workoutVM.carriedOpening(for: exercise, setNumber: nextSetNumber) {
            weight = carried.displayWeight
            reps = carried.reps
        }
        let unit = MassUnitPreferences.unit
        let displayWeight = MassMath.display(fromPounds: weight, unit: unit)
        let prefill = FocusTargetLogic.Prefill(
            weight: displayWeight,
            reps: reps,
            weightDelta: plannedForNext == nil ? legacy.weightDelta : nil,
            repsDelta: plannedForNext == nil ? legacy.repsDelta : nil,
            isWarmup: WarmupPolicy.nextTag(planSaysWarmup: resolved.isWarmup),
            isEachSide: plannedForNext?.isEachSide ?? sessionLast?.isEachSide ?? false,
            isAssisted: preferAssist || exercise.loadMode == .assist
        )
        return (prefill, resolved.line.text(unit: unit))
    }

    /// Best working set of the most recent completed session — dress baseline
    /// (warmups excluded; matches ProgressionService.bestSet).
    private func lastSessionBestSet() -> (weight: Double, reps: Int)? {
        guard let lastRecord = lastCompletedRecord else { return nil }
        // Use effective load so assisted progress (less assist) tracks correctly.
        let sets = lastRecord.loggedSetsArray.map {
            (weight: $0.effectiveLoadLbs(), reps: $0.reps, isWarmup: $0.isWarmup)
        }
        return FocusTargetLogic.lastBest(from: sets)
    }

    private var historyDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    historyExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("History")
                        .textCase(.uppercase)
                        .font(.uplift.text(11, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Color.uplift.fgDim)
                    Text("\(historyEntries.count)")
                        .font(.uplift.mono(11, weight: .semibold))
                        .foregroundStyle(Color.uplift.fgFaint)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.uplift.fgDim)
                        .rotationEffect(.degrees(historyExpanded ? 90 : 0))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("History, \(historyEntries.count) earlier sessions")
            .accessibilityHint(historyExpanded ? "Collapse" : "Expand earlier sessions")

            if historyExpanded {
                PrevSessionsStrip(entries: historyEntries)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.bottom, historyExpanded ? 0 : 6)
    }

    private func commitSet(_ focusVM: FocusViewModel) {
        let unit = MassUnitPreferences.unit
        let entered = focusVM.weight
        let weight = MassMath.storedPounds(fromEntered: entered, unit: unit)
        let offered = MassMath.storedPounds(fromEntered: focusVM.offeredWeight, unit: unit)
        let reps = max(1, Int(focusVM.reps.rounded()))
        let isWarmup = focusVM.isWarmup
        let isEachSide = focusVM.isEachSide
        let isAssisted = focusVM.isAssisted || exercise.loadMode == .assist
        focusVM.weight = entered
        ExerciseAssistPreferences.setPrefersAssist(isAssisted, for: exercise.id)
        let loggedTheOffer = MassMath.sameDisplayed(weight, offered, unit: unit)
        let setNumber = (focusVM.editingSetID.flatMap { id in loggedSets.first { $0.id == id }?.setNumber })
            ?? (loggedSets.count + 1)

        if let editingID = focusVM.editingSetID,
           let set = loggedSets.first(where: { $0.id == editingID }) {
            let previousWeight = set.weightLbs
            // Keep the stored weight and original entry unless the weight itself was edited.
            let entry = MassMath.editedEntry(
                previousPounds: set.weightLbs,
                previousEnteredValue: set.enteredValue,
                previousEnteredUnit: set.enteredUnit,
                newDisplay: entered,
                unit: unit
            )
            let weight = entry.pounds
            let repsOnly = MassMath.sameStoredPounds(previousWeight, weight) && set.reps != reps
            workoutVM.updateSet(
                set,
                weight: weight,
                reps: reps,
                isWarmup: isWarmup,
                isEachSide: isEachSide,
                isAssisted: isAssisted,
                enteredValue: entry.enteredValue,
                enteredUnit: entry.enteredUnit
            )
            workoutVM.applyCarry(
                exercise: exercise,
                setNumber: set.setNumber,
                newWeight: weight,
                isWarmup: isWarmup,
                loggedTheOffer: MassMath.sameStoredPounds(previousWeight, weight),
                repsOnly: repsOnly
            )
            focusVM.clearSelectionAfterSave()
            return
        }

        workoutVM.addSet(
            exercise: exercise,
            weight: weight,
            reps: reps,
            isWarmup: isWarmup,
            isEachSide: isEachSide,
            isAssisted: isAssisted,
            offeredWeight: offered,
            loadMode: exercise.loadMode == .bar && isAssisted ? .assist : exercise.loadMode,
            enteredValue: entered,
            enteredUnit: unit
        )
        workoutVM.applyCarry(
            exercise: exercise,
            setNumber: setNumber,
            newWeight: weight,
            isWarmup: isWarmup,
            loggedTheOffer: loggedTheOffer,
            repsOnly: false
        )
        workoutVM.markCarryRowLogged(exercise: exercise, setNumber: setNumber)
        let opening = currentPrefill()
        focusVM.apply(prefill: opening.0, openingLine: opening.1)
        // Circuits feel like straight sets: same screen and Log set. Inside a round the
        // app goes straight to the next lift with no rest; rest runs once after each round.
        if let circuit = workoutVM.circuitStep(after: exercise, wasWarmup: isWarmup) {
            let roundBreak = circuit.step.restAfterRound
                ? workoutVM.circuitRoundMembers(for: exercise).flatMap { CircuitRounds.roundBreak(group: $0.group, members: $0.members) }
                : nil
            if circuit.step.restAfterRound, RestTimerPreferences.isEnabled {
                if let roundBreak {
                    // Between rounds: round-complete panel plus the normal rest timer.
                    workoutVM.beginCircuitBreak(roundBreak, seconds: Double(circuit.restSeconds), exercise: exercise)
                } else {
                    workoutVM.startRest(seconds: Double(circuit.restSeconds), exercise: exercise)
                }
            }
            if circuit.step.staysForDone {
                // His last set on this lift: stay so he can tap Done here, the same
                // as a standalone lift. Done then moves on (Lee, Nov 11 2026).
            } else if let nextID = circuit.step.next, nextID != exercise.id {
                onJumpTo?(nextID)
            } else if circuit.step.next == nil {
                // Last round done: back to the list, like finishing a lift's last set.
                dismiss()
            }
        } else {
            workoutVM.startRestAfterSet(for: exercise)
        }
    }

    /// Reads the mutation epoch so the pill redraws as soon as a step is picked.
    private var machineStepsPillText: String {
        _ = workoutVM.setMutationEpoch
        return MachineSteps.pillLabel(for: stack)
    }

    /// This lift's machine step in the unit on screen, for the weight stepper's +/−.
    private var machineStepForStepper: Double? {
        MachineSteps.stepperStep(for: stack, unit: MassUnitPreferences.unit)
    }

    /// Save the step, then move the weight on screen onto a real machine weight right away.
    private func chooseMachineStep(_ step: Double?) {
        workoutVM.applyTypedStack(exercise: exercise, step: step)
        focusVM?.adoptMachineStep(machineStepForStepper)
        guard let focusVM, let stack = self.stack else { return }
        let unit = MassUnitPreferences.unit
        let snapped = MachineSteps.snappedDisplay(focusVM.weight, unit: unit, stack: stack)
        if !MassMath.sameDisplayed(
            MassMath.pounds(fromDisplay: snapped, unit: unit),
            MassMath.pounds(fromDisplay: focusVM.weight, unit: unit),
            unit: unit
        ) {
            focusVM.weight = snapped
            focusVM.userEdited()
        }
    }

    private var carryUndoLine: some View {
        Group {
            if let line = workoutVM.carryLine(for: exercise) {
                HStack(spacing: 8) {
                    Text(line)
                        .font(.uplift.text(12, weight: .medium))
                        .foregroundStyle(Color.uplift.fg)
                    Spacer(minLength: 0)
                    Button("Undo") { workoutVM.undoCarry(for: exercise) }
                        .font(.uplift.text(13, weight: .semibold))
                        .foregroundStyle(Color.uplift.accent)
                        .accessibilityIdentifier(AccessibilityID.focusCarryUndo)
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func warmupRampRow(_ focusVM: FocusViewModel) -> some View {
        Group {
            if exercise.suggestWarmupRamp, loggedSets.isEmpty {
                let working = MassMath.storedPounds(fromEntered: focusVM.offeredWeight, unit: MassUnitPreferences.unit)
                let ramp = WarmupPolicy.ramp(workingWeight: working, stack: stack)
                if !ramp.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(ramp.enumerated()), id: \.offset) { _, step in
                            Button {
                                focusVM.loadFromHistory(weight: MassMath.display(fromPounds: step.weight, unit: MassUnitPreferences.unit), reps: step.reps, isWarmup: true)
                            } label: {
                                Text("\(MassMath.format(step.weight, unit: MassUnitPreferences.unit))×\(step.reps)")
                                    .font(.uplift.mono(11, weight: .semibold))
                                    .foregroundStyle(Color.uplift.customBadge)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.uplift.customBadge.opacity(0.16)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(AccessibilityID.focusWarmupRamp)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }
}

/// Plate math for the weight on the stepper. Reads `focusVM.weight` here, not in
/// FocusView's body, so a + or − tap redraws this line instead of the whole screen.
struct FocusPlateReadout: View {
    let focusVM: FocusViewModel

    var body: some View {
        // focusVM.weight is already in the display unit.
        Text(PlateLinePolicy.readout(displayedWeight: focusVM.weight, unit: MassUnitPreferences.unit).text)
            .font(.uplift.mono(11, weight: .medium))
            .foregroundStyle(Color.uplift.fgDim)
            .accessibilityIdentifier(AccessibilityID.focusPlates)
    }
}

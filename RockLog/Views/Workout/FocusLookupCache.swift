//  Nov 29 speed pass: Focus used to re-run the prior-session and machine-step
//  lookups four to six times per redraw (each one reading the workout table).
//  This keeps one answer per lift until a set, the mode, the session or the gym
//  changes. The answers are the same calls as before, made once.

import Foundation

@MainActor
final class FocusLookupCache {
    struct Key: Equatable {
        var exerciseID: UUID
        var epoch: Int
        var mode: TrainingMode
        var sessionID: UUID?
        var gymRaw: String?
        /// Machine steps or past sessions edited elsewhere (see HistoryRevision).
        var historyRevision: Int
    }

    private(set) var key: Key?
    private(set) var history: (record: ExerciseRecord?, usedHome: Bool) = (nil, false)
    private(set) var stack: StackDefinition?
    private var entries: [PrevSessionsStripData.Entry]?
    /// Number of times the lookups actually ran. Tests read this.
    private(set) var computeCount = 0

    /// Reads the inputs through the view model, so a SwiftUI body that calls
    /// this still redraws when a set is logged or the mode flips.
    func refreshIfNeeded(workoutVM: WorkoutViewModel, exercise: Exercise) {
        let next = Key(
            exerciseID: exercise.id,
            epoch: workoutVM.setMutationEpoch,
            mode: workoutVM.selectedMode,
            sessionID: workoutVM.activeSession?.id,
            gymRaw: AppDefaults.local.string(forKey: GymLibrary.activeKey),
            historyRevision: HistoryRevision.of(workoutVM.modelContext).value
        )
        guard next != key else { return }
        key = next
        computeCount += 1
        history = workoutVM.historyRecord(for: exercise, mode: next.mode)
        stack = workoutVM.stackDefinition(for: exercise)
        entries = nil
        // The first lookup can store Home as the active gym; key on what was used.
        key?.gymRaw = AppDefaults.local.string(forKey: GymLibrary.activeKey)
    }

    /// Older sessions (not the most recent) for the History strip. Built on first use.
    func historyEntries(workoutVM: WorkoutViewModel, exercise: Exercise) -> [PrevSessionsStripData.Entry] {
        refreshIfNeeded(workoutVM: workoutVM, exercise: exercise)
        if let entries { return entries }
        let lastID = history.record?.id
        let sessions = exercise.completedRecords(
            mode: workoutVM.selectedMode,
            excludingSessionID: workoutVM.activeSession?.id
        )
            .filter { $0.id != lastID }
            .sorted { ($0.session?.date ?? .distantPast) < ($1.session?.date ?? .distantPast) }
            .map { record in
                PrevSessionsStripData.SessionSets(
                    id: record.id,
                    date: record.session?.date ?? .distantPast,
                    sets: record.loggedSetsArray
                        .sorted { $0.setNumber < $1.setNumber }
                        .map { .init(weight: $0.weightLbs, reps: $0.reps) }
                )
            }
        let built = PrevSessionsStripData.entries(from: sessions)
        entries = built
        return built
    }
}

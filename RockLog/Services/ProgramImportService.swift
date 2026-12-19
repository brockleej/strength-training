//  Merge a rocklog.program file into the live store. Never deletes history
//  or the library, and never touches the split. Two ways in: replace the
//  next N waiting workouts (N = the file's count) or add to the end.
//  Exercise match: UUID, then name.

import Foundation
import SwiftData

struct ProgramImportSummary: Equatable {
    var blockName: String
    var sessionCount: Int
    var weekCount: Int
    var createdExerciseCount: Int
    var skippedDuplicateSessionCount: Int
    /// Lifts whose Home machine step came from the file's `weightIncrementLbs`.
    var machineStepsSet: Int = 0
    /// Lifts where a step he picked on the phone was kept over the file's.
    var machineStepsKept: Int = 0
    /// Waiting workouts that Replace removed to make room.
    var replacedCount: Int = 0
}

/// How an opened file lands in the plan.
enum ProgramImportMode: Equatable {
    /// Swap the next N waiting workouts for the file's N. The rest follow in order.
    case replaceNext
    /// Put the file after everything already planned, as one block.
    case addToEnd
}

/// Copy for the one alert shown when a planned-workout file is opened.
struct ProgramImportPrompt: Equatable {
    var title: String
    var message: String
    var replaceTitle: String
    var addTitle: String
    var cancelTitle: String
    /// Workouts in the file (N).
    var incomingCount: Int
    /// The next workouts Replace would swap out, in order.
    var replacedNames: [String]
}

struct ProgramImportResult: Equatable {
    var blockID: UUID
    var summary: ProgramImportSummary
}

struct ProgramSplitDayPlan: Equatable {
    var name: String
    var exercises: [ProgramSplitExercise]
}

struct ProgramSplitExercise: Equatable {
    var id: UUID
    var name: String
}

enum ProgramImportService {
    static let addToEndTitle = "Add to the end of my plan"
    static let importCancelTitle = "Cancel"
    static let importSplitTitle = "Replace your training split?"
    static let importSplitConfirmTitle = "Replace my split"
    static let importSplitCancelTitle = "Cancel"
    static let keepPlannedAfterSplitTitle = "Keep remaining planned workouts?"
    static let keepPlannedAfterSplitConfirmTitle = "Keep them"
    static let removePlannedAfterSplitTitle = "Remove leftover plan"

    static func importSplitMessage() -> String {
        "Your days and the lifts on each day will be replaced by this file. Finished workouts stay in History."
    }

    static func keepPlannedAfterSplitMessage() -> String {
        "This split does not add new planned workouts. Keep the ones still waiting, or delete them. Finished workouts stay in History."
    }

    static func importSplitResultMessage(removedUnusedPlan: Bool) -> String {
        removedUnusedPlan
            ? "Training split updated. Leftover planned workouts were removed. History is unchanged."
            : "Training split updated. History is unchanged."
    }

    @MainActor
    static func hasUnusedPlannedSessions(context: ModelContext) -> Bool {
        let all = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        return !PlannedBlockQueue.unusedSessions(in: all).isEmpty
    }

    /// "1 workout", "4 workouts", or "24 workouts over 8 weeks". A one-day file is never "1 week".
    static func planAmount(sessionCount: Int, weekCount: Int) -> String {
        let sessions = max(1, sessionCount)
        let sessionText = sessions == 1 ? "1 workout" : "\(sessions) workouts"
        guard sessions > 1, weekCount > 1 else { return sessionText }
        return "\(sessionText) over \(weekCount) weeks"
    }

    private static func workoutsText(_ count: Int) -> String {
        count == 1 ? "1 workout" : "\(count) workouts"
    }

    // MARK: - The one import alert

    static func promptTitle(count: Int) -> String {
        "Add \(workoutsText(max(1, count))) from this file?"
    }

    static func replaceButtonTitle(count: Int, firstName: String?) -> String {
        if count == 1 {
            guard let firstName, !firstName.isEmpty else { return "Replace my next workout" }
            return "Replace my next workout (\(firstName))"
        }
        return "Replace my next \(count) workouts"
    }

    /// "Legs, Push, Pull", capped so a long file keeps the alert short.
    static func nameList(_ names: [String], limit: Int = 8) -> String {
        guard names.count > limit else { return names.joined(separator: ", ") }
        let shown = names.prefix(limit).joined(separator: ", ")
        return "\(shown), and \(names.count - limit) more"
    }

    /// `upcoming` is what Replace would swap out. `fromPlan` is true when those
    /// are waiting planned workouts, false when they are the next split days.
    static func promptMessage(count: Int, upcoming: [String], fromPlan: Bool) -> String {
        let n = max(1, count)
        if upcoming.isEmpty {
            return n == 1
                ? "You have nothing planned yet, so this will be your next workout."
                : "You have nothing planned yet, so these will be your next workouts."
        }
        if fromPlan, upcoming.count < n {
            let left = workoutsText(upcoming.count)
            let pronoun = upcoming.count == 1 ? "it" : "them"
            return "Your plan only has \(left) left. This will replace \(pronoun): \(nameList(upcoming)). "
                + "Finished workouts in History are never changed."
        }
        if n == 1 {
            return "This will replace your next workout: \(upcoming[0]). Everything after it stays in order."
        }
        return "This will replace your next \(n) workouts: \(nameList(upcoming)). Everything after them stays in order."
    }

    static func importPrompt(count: Int, upcoming: [String], fromPlan: Bool) -> ProgramImportPrompt {
        let n = max(1, count)
        let names = Array(upcoming.prefix(n))
        return ProgramImportPrompt(
            title: promptTitle(count: n),
            message: promptMessage(count: n, upcoming: names, fromPlan: fromPlan),
            replaceTitle: replaceButtonTitle(count: n, firstName: names.first),
            addTitle: addToEndTitle,
            cancelTitle: importCancelTitle,
            incomingCount: n,
            replacedNames: names
        )
    }

    /// The next `count` split days, starting at what Today would suggest and
    /// walking the cycle. Used when no planned workouts are waiting.
    static func upcomingSplitDays(
        count: Int,
        orderedDays: [DayType],
        stamps: [SplitScheduleLogic.SessionStamp],
        mode: SplitScheduleMode,
        carryoverDayNames: [String]
    ) -> [String] {
        guard count > 0,
              let first = SplitScheduleLogic.suggestedDay(
                orderedDays: orderedDays,
                sessions: stamps,
                mode: mode,
                carryoverDayNames: carryoverDayNames
              )
        else { return [] }
        let cycle = SplitScheduleLogic.cycleDays(from: orderedDays)
        guard !cycle.isEmpty else { return [first.rawValue] }
        var index = cycle.firstIndex(where: { $0.rawValue == first.rawValue })
        var names = [first.rawValue]
        while names.count < count {
            let next = ((index ?? -1) + 1) % cycle.count
            names.append(cycle[next].rawValue)
            index = next
        }
        return names
    }

    /// The alert for this file on this phone: the next N waiting workouts,
    /// or the next N split days when nothing is waiting.
    @MainActor
    static func importPrompt(for document: ProgramDocument, context: ModelContext) -> ProgramImportPrompt {
        let count = max(1, document.block.sessions.count)
        let all = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let waiting = PlannedBlockQueue.unusedSessions(in: all)
        if !waiting.isEmpty {
            let names = waiting.prefix(count).map {
                PlannedBlockQueue.trackedDayTitle(dayName: $0.day.rawValue, track: $0.track)
            }
            return importPrompt(count: count, upcoming: Array(names), fromPlan: true)
        }
        let stamps = all.filter(\.isCompleted).map {
            SplitScheduleLogic.SessionStamp(dayName: $0.day.rawValue, date: $0.date)
        }
        let names = upcomingSplitDays(
            count: count,
            orderedDays: DayTypeRegistry.shared.activeDays,
            stamps: stamps,
            mode: SplitSchedulePreferences.mode,
            carryoverDayNames: SplitSchedulePreferences.carryoverDayNames
        )
        return importPrompt(count: count, upcoming: names, fromPlan: false)
    }

    static func resultMessage(summary: ProgramImportSummary, mode: ProgramImportMode) -> String {
        if summary.sessionCount == 0 {
            return "Those planned workouts are already on this phone."
        }
        let amount = planAmount(sessionCount: summary.sessionCount, weekCount: summary.weekCount)
        let lead: String
        if mode == .replaceNext, summary.replacedCount > 0 {
            lead = "Replaced your next \(workoutsText(summary.replacedCount)) with \(amount)."
        } else if mode == .addToEnd {
            lead = "Added \(amount) to the end of your plan."
        } else {
            lead = "Added \(amount) to your plan."
        }
        return "\(lead) Your history is unchanged.\(machineStepLine(summary))"
    }

    private static func machineStepLine(_ summary: ProgramImportSummary) -> String {
        guard summary.machineStepsSet > 0 else { return "" }
        let lifts = summary.machineStepsSet == 1 ? "1 lift" : "\(summary.machineStepsSet) lifts"
        return " Machine steps set for \(lifts)."
    }

    /// Unique days in file order, each with first-seen lifts (id, then name).
    static func splitSchedule(from document: ProgramDocument) -> [ProgramSplitDayPlan] {
        var days: [ProgramSplitDayPlan] = []
        var indexByKey: [String: Int] = [:]
        for session in document.block.sessions {
            let name = session.dayType.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.caseInsensitiveCompare("Unassigned") != .orderedSame else {
                continue
            }
            let key = name.lowercased()
            if indexByKey[key] == nil {
                indexByKey[key] = days.count
                days.append(ProgramSplitDayPlan(name: name, exercises: []))
            }
            guard let dayIndex = indexByKey[key] else { continue }
            var seenIDs = Set(days[dayIndex].exercises.map(\.id))
            var seenNames = Set(days[dayIndex].exercises.map { nameKey($0.name) })
            for exercise in session.exercises {
                let trimmed = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let keyName = nameKey(trimmed)
                if seenIDs.contains(exercise.id) || seenNames.contains(keyName) { continue }
                seenIDs.insert(exercise.id)
                seenNames.insert(keyName)
                days[dayIndex].exercises.append(
                    ProgramSplitExercise(id: exercise.id, name: trimmed)
                )
            }
        }
        return days
    }

    /// Apply a `rocklog.split` file: ensure lifts exist, then replace the split.
    /// Does not create planned sessions. `removeUnusedPlan` drops leftover
    /// planned days after the split is applied. History stays.
    @MainActor
    static func importSplit(
        _ document: ProgramDocument,
        context: ModelContext,
        removeUnusedPlan: Bool = false
    ) throws {
        try ProgramCodec.validateValues(document)
        guard document.format == ProgramFormat.splitFormatName else {
            throw ProgramDocument.ProgramFormatError.wrongFormat(document.format)
        }
        guard !document.block.sessions.isEmpty else {
            throw ProgramDocument.ProgramFormatError.emptyBlock
        }

        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var byID: [UUID: Exercise] = [:]
        var byName: [String: Exercise] = [:]
        for exercise in exercises {
            byID[exercise.id] = exercise
            let key = nameKey(exercise.name)
            if byName[key] == nil {
                byName[key] = exercise
            }
        }
        for session in document.block.sessions {
            for payload in session.exercises {
                _ = resolveExercise(
                    payload: payload,
                    byID: &byID,
                    byName: &byName,
                    context: context
                )
            }
        }
        try context.save()
        replaceSplit(from: document, context: context)
        if removeUnusedPlan {
            removeUnusedPlannedSessions(context: context)
        }
    }

    /// Replace the live split (days + which lifts sit on each day). History,
    /// the library, and planned sessions stay. Call after a successful import
    /// so exercise IDs/names already match the store.
    @MainActor
    static func replaceSplit(from document: ProgramDocument, context: ModelContext) {
        let schedule = splitSchedule(from: document)
        guard !schedule.isEmpty else { return }

        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var byID: [UUID: Exercise] = [:]
        var byName: [String: Exercise] = [:]
        for exercise in exercises {
            byID[exercise.id] = exercise
            let key = nameKey(exercise.name)
            if byName[key] == nil {
                byName[key] = exercise
            }
        }

        var plans: [DayPlanBackup] = []
        for day in schedule {
            var ids: [UUID] = []
            var seen = Set<UUID>()
            for item in day.exercises {
                let resolved = byID[item.id] ?? byName[nameKey(item.name)]
                guard let exercise = resolved, seen.insert(exercise.id).inserted else { continue }
                ids.append(exercise.id)
            }
            plans.append(DayPlanBackup(dayName: day.name, exerciseIDs: ids))
        }

        DayTypeRegistry.shared.replaceDays(names: schedule.map(\.name), context: context)
        _ = SeedData.applyDayPlanSnapshot(plans, context: context, replaceAllMembership: true)
        SeedData.storeDayPlanSnapshot(plans)
        SeedData.persistUserPlan(context: context)
        DayTypeRegistry.shared.reload(context: context)
    }

    static func weekCount(from dates: [Date], calendar: Calendar = .current) -> Int {
        guard let first = dates.min(), let last = dates.max() else { return 0 }
        let start = calendar.startOfDay(for: first)
        let end = calendar.startOfDay(for: last)
        let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, Int(ceil(Double(days + 1) / 7.0)))
    }

    /// Delete planned sessions that have not been started. Finished workouts stay.
    @MainActor
    static func removeUnusedPlannedSessions(context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let unused = PlannedBlockQueue.unusedSessions(in: all)
        for session in unused {
            context.delete(session)
        }
        let blocks = (try? context.fetch(FetchDescriptor<TrainingBlock>())) ?? []
        for block in blocks where block.sessionsArray.isEmpty {
            context.delete(block)
        }
        ModelSave.logged(context, action: "ProgramImportService")
    }

    /// Merge the file’s sessions. Dates stay as written.
    /// `.addToEnd` puts them after every waiting workout as one block.
    /// `.replaceNext` removes the next N waiting workouts (N = the file’s count)
    /// and puts the file there; the rest follow in order. History is never touched.
    @MainActor
    static func importDocument(
        _ document: ProgramDocument,
        context: ModelContext,
        mode: ProgramImportMode = .addToEnd
    ) throws -> ProgramImportResult {
        try ProgramCodec.validateValues(document)
        let sessions = document.block.sessions
        guard !sessions.isEmpty else {
            throw ProgramDocument.ProgramFormatError.emptyBlock
        }

        let before = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        let waiting = PlannedBlockQueue.unusedSessions(in: before)
        var orderBase = (waiting.map(\.planOrder).max() ?? -1) + 1
        var tail: [WorkoutSession] = []
        var replaced = 0
        if mode == .replaceNext {
            orderBase = 0
            // A file session already on the phone is skipped, so it must not cost a slot.
            let candidates = Array(waiting.prefix(sessions.count))
            let staying = Set(before.map(\.id)).subtracting(candidates.map(\.id))
            let incoming = sessions.filter { !staying.contains($0.id) }.count
            let victims = Array(candidates.prefix(incoming))
            tail = Array(waiting.dropFirst(victims.count))
            replaced = victims.count
            if !victims.isEmpty {
                for victim in victims { context.delete(victim) }
                let blocks = (try? context.fetch(FetchDescriptor<TrainingBlock>())) ?? []
                for block in blocks where block.sessionsArray.allSatisfy({ victims.contains($0) }) {
                    context.delete(block)
                }
                ModelSave.logged(context, action: "ProgramImportService")
            }
        }

        let existingSessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        var existingIDs = Set(existingSessions.map(\.id))

        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var byID: [UUID: Exercise] = [:]
        var byName: [String: Exercise] = [:]
        for exercise in exercises {
            byID[exercise.id] = exercise
            let key = Self.nameKey(exercise.name)
            if byName[key] == nil {
                byName[key] = exercise
            }
        }

        let startDate = Calendar.current.startOfDay(
            for: sessions.map(\.date).min() ?? document.block.startDate
        )
        let block = TrainingBlock(
            name: document.block.name,
            startDate: startDate,
            notes: document.block.notes ?? ""
        )
        ExplicitPersistentID.pin(document.block.id, assign: { block.id = $0 }) {
            context.insert(block)
        }

        var createdExercises = 0
        var created: [WorkoutSession] = []
        var imported = 0
        var skipped = 0
        /// Lift id → the file's machine step in pounds. Last mention wins.
        var increments: [UUID: Double] = [:]

        // File order is the queue. Same dayType twice in a week stays two sessions.
        for payload in sessions {
            if existingIDs.contains(payload.id) {
                skipped += 1
                continue
            }

            let dayType = DayType(rawValue: payload.dayType)
            let session = WorkoutSession(
                dayType: dayType,
                date: payload.date,
                rotationTrack: RotationTrack(storage: payload.rotationTrack)
            )
            session.notes = payload.notes ?? ""
            session.isCompleted = false
            session.planStatus = .planned
            session.planOrder = orderBase + imported
            session.followsSessionRoster = true
            session.trainingBlock = block
            ExplicitPersistentID.pin(payload.id, assign: { session.id = $0 }) {
                context.insert(session)
            }
            if block.sessions == nil { block.sessions = [] }
            block.sessions?.append(session)

            for (index, exercisePayload) in payload.exercises.enumerated() {
                let resolved = resolveExercise(
                    payload: exercisePayload,
                    byID: &byID,
                    byName: &byName,
                    context: context
                )
                if resolved.created { createdExercises += 1 }
                let increment = exercisePayload.weightIncrementLbs.flatMap { MachineIncrement.isValid($0) ? $0 : nil }
                if let increment { increments[resolved.exercise.id] = increment }

                let mode = TrainingMode(rawValue: exercisePayload.trainingMode ?? "")
                    ?? .highWeightLowReps
                let record = ExerciseRecord(trainingMode: mode, sortOrder: index)
                record.exercise = resolved.exercise
                record.session = session
                record.notes = exercisePayload.notes ?? ""
                context.insert(record)
                if session.exerciseRecords == nil { session.exerciseRecords = [] }
                session.exerciseRecords?.append(record)

                let fileUnit = MassUnit(rawValue: document.weightUnit ?? "") ?? .pounds
                for setPayload in exercisePayload.sets.sorted(by: { $0.setNumber < $1.setNumber }) {
                    // Targets land on a weight this machine can load.
                    let target = increment.map { MachineIncrement.rounded(setPayload.weightLbs, toStep: $0) }
                        ?? setPayload.weightLbs
                    let set = SetRecord(
                        setNumber: setPayload.setNumber,
                        weightLbs: target,
                        reps: max(0, setPayload.reps),
                        isWarmup: setPayload.resolvedWarmup,
                        isEachSide: setPayload.resolvedEachSide,
                        isAssisted: setPayload.resolvedAssisted,
                        isTarget: true
                    )
                    set.stampEntered(target, unit: increment == nil ? fileUnit : .pounds)
                    set.completedAt = payload.date
                    set.exerciseRecord = record
                    context.insert(set)
                    if record.sets == nil { record.sets = [] }
                    record.sets?.append(set)
                }
            }

            existingIDs.insert(payload.id)
            created.append(session)
            imported += 1
        }

        // Replace: the file takes the front, the waiting rest follows in its old order.
        if mode == .replaceNext, imported > 0 {
            for (position, session) in (created + tail).enumerated() {
                session.planOrder = position
            }
        }

        if imported == 0 {
            context.delete(block)
        }
        let steps = imported > 0 ? applyMachineIncrements(increments, context: context) : (set: 0, kept: 0)
        try context.save()

        let summary = ProgramImportSummary(
            blockName: document.block.name,
            sessionCount: imported,
            weekCount: weekCount(from: sessions.map(\.date)),
            createdExerciseCount: createdExercises,
            skippedDuplicateSessionCount: skipped,
            machineStepsSet: steps.set,
            machineStepsKept: steps.kept,
            replacedCount: replaced
        )
        return ProgramImportResult(blockID: block.id, summary: summary)
    }

    /// The file's step becomes the lift's typed Home step. A step he already picked
    /// on the phone for that lift at Home wins, so a file never overwrites his machine.
    @MainActor
    static func applyMachineIncrements(_ increments: [UUID: Double], context: ModelContext) -> (set: Int, kept: Int) {
        guard !increments.isEmpty,
              GymLibrary.storeHasGyms(context),
              context.container.schema.entities.contains(where: { $0.name == "MachineStackProfile" })
        else { return (0, 0) }
        let home = GymLibrary.ensureHome(in: context)
        var set = 0
        var kept = 0
        for (exerciseID, pounds) in increments.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            if let existing = StackProfileStore.profile(gymID: home.id, exerciseID: exerciseID, in: context),
               existing.definition.origin == .typed,
               existing.definition.isActive {
                kept += 1
                continue
            }
            let profile = StackProfileStore.findOrCreate(gymID: home.id, exerciseID: exerciseID, in: context)
            profile.applyTyped(step: pounds, pins: [], unit: .pounds)
            set += 1
        }
        return (set, kept)
    }

    private static func nameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func resolveExercise(
        payload: ProgramExercisePayload,
        byID: inout [UUID: Exercise],
        byName: inout [String: Exercise],
        context: ModelContext
    ) -> (exercise: Exercise, created: Bool) {
        if let existing = byID[payload.id] {
            return (existing, false)
        }
        let key = nameKey(payload.name)
        if let existing = byName[key] {
            byID[payload.id] = existing
            return (existing, false)
        }

        let exercise = Exercise.make(
            name: payload.name,
            dayType: nil,
            muscleGroup: payload.muscleGroup ?? "",
            isCustom: true
        )
        ExplicitPersistentID.pin(payload.id, assign: { exercise.id = $0 }) {
            context.insert(exercise)
        }
        byID[payload.id] = exercise
        byName[key] = exercise
        return (exercise, true)
    }
}

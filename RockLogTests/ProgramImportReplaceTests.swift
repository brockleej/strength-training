//
//  ProgramImportReplaceTests.swift
//  RockLogTests
//
//  The one import alert: Replace my next N workouts, or Add to the end.
//  Synthetic fixtures only.
//

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class ProgramImportReplaceTests: RockLogStoreTestCase {

    // MARK: - Replace

    func test_replaceNext_n1_swapsOnlyTheNextWorkout() throws {
        let context = container.mainContext
        seedWaiting(["Legs", "Push", "Pull"], context: context)

        let result = try ProgramImportService.importDocument(
            document(days: ["Hotel Legs"]), context: context, mode: .replaceNext
        )

        XCTAssertEqual(try queueNames(context), ["Hotel Legs", "Push", "Pull"])
        XCTAssertEqual(try queueOrders(context), [0, 1, 2])
        XCTAssertEqual(result.summary.sessionCount, 1)
        XCTAssertEqual(result.summary.replacedCount, 1)
    }

    func test_replaceNext_n3_swapsTheNextThree_andKeepsTheRestInOrder() throws {
        let context = container.mainContext
        seedWaiting(["A", "B", "C", "D", "E"], context: context)

        let result = try ProgramImportService.importDocument(
            document(days: ["H1", "H2", "H3"]), context: context, mode: .replaceNext
        )

        XCTAssertEqual(try queueNames(context), ["H1", "H2", "H3", "D", "E"])
        XCTAssertEqual(try queueOrders(context), [0, 1, 2, 3, 4])
        XCTAssertEqual(result.summary.replacedCount, 3)
    }

    func test_replaceNext_moreThanRemaining_replacesWhatIsLeft_andAddsAll() throws {
        let context = container.mainContext
        seedWaiting(["A", "B"], context: context)

        let result = try ProgramImportService.importDocument(
            document(days: ["H1", "H2", "H3"]), context: context, mode: .replaceNext
        )

        XCTAssertEqual(try queueNames(context), ["H1", "H2", "H3"])
        XCTAssertEqual(try queueOrders(context), [0, 1, 2])
        XCTAssertEqual(result.summary.sessionCount, 3)
        XCTAssertEqual(result.summary.replacedCount, 2)
    }

    func test_replaceNext_noLeftoverPlan_becomesTheQueue_andTouchesNothingElse() throws {
        let context = container.mainContext
        DayTypeRegistry.shared.replaceDays(names: ["Push", "Pull", "Legs"], context: context)
        let daysBefore = DayTypeRegistry.shared.activeDays.map(\.rawValue)

        let result = try ProgramImportService.importDocument(
            document(days: ["H1", "H2"]), context: context, mode: .replaceNext
        )

        XCTAssertEqual(try queueNames(context), ["H1", "H2"])
        XCTAssertEqual(try queueOrders(context), [0, 1])
        XCTAssertEqual(result.summary.replacedCount, 0)
        XCTAssertEqual(DayTypeRegistry.shared.activeDays.map(\.rawValue), daysBefore, "split is never changed")
    }

    func test_replaceNext_neverTouchesHistory() throws {
        let context = container.mainContext
        let finished = seedCompleted("Legs", context: context)
        seedWaiting(["A", "B"], context: context)

        _ = try ProgramImportService.importDocument(
            document(days: ["H1", "H2"]), context: context, mode: .replaceNext
        )

        let all = try context.fetch(FetchDescriptor<WorkoutSession>())
        let kept = try XCTUnwrap(all.first { $0.id == finished.id })
        XCTAssertTrue(kept.isCompleted)
        XCTAssertEqual(kept.exerciseRecordsArray.count, 1)
        XCTAssertEqual(all.filter(\.isCompleted).count, 1)
    }

    func test_replaceNext_sameFileAgain_doesNotDuplicate() throws {
        let context = container.mainContext
        let file = document(days: ["H1"])
        _ = try ProgramImportService.importDocument(file, context: context, mode: .addToEnd)
        seedWaiting(["Y", "Z"], context: context, startingAt: 5)
        XCTAssertEqual(try queueNames(context), ["H1", "Y", "Z"])

        _ = try ProgramImportService.importDocument(file, context: context, mode: .replaceNext)

        XCTAssertEqual(try queueNames(context), ["H1", "Y", "Z"])
        let ids = try context.fetch(FetchDescriptor<WorkoutSession>()).map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func test_replaceNext_fileAlreadyFinished_removesNothing() throws {
        let context = container.mainContext
        let finished = seedCompleted("Legs", context: context)
        seedWaiting(["A", "B"], context: context)
        var file = document(days: ["H1"])
        file.block.sessions[0].id = finished.id

        let result = try ProgramImportService.importDocument(file, context: context, mode: .replaceNext)

        XCTAssertEqual(result.summary.sessionCount, 0)
        XCTAssertEqual(result.summary.replacedCount, 0)
        XCTAssertEqual(try queueNames(context), ["A", "B"])
    }

    func test_replaceNext_rejectedFile_removesNothing() throws {
        let context = container.mainContext
        seedWaiting(["A", "B"], context: context)
        var bad = document(days: ["H1"])
        bad.block.sessions[0].exercises[0].sets[0].weightLbs = 10_001

        XCTAssertThrowsError(try ProgramImportService.importDocument(bad, context: context, mode: .replaceNext))
        XCTAssertEqual(try queueNames(context), ["A", "B"])
    }

    // MARK: - Add to the end (interleave regression)

    /// 1.2.4 restarted planOrder at 0 for every import, so a new file tied with the
    /// waiting workouts and slid in front of them.
    func test_addToEnd_appendsAfterWaitingWorkouts_neverInterleaved() throws {
        let context = container.mainContext
        seedWaiting(["A", "B", "C"], context: context)
        // Earlier file dates must not win a tie against the waiting queue.
        let early = Date(timeIntervalSince1970: 1_000_000)

        let result = try ProgramImportService.importDocument(
            document(days: ["H1", "H2"], firstDate: early), context: context, mode: .addToEnd
        )

        XCTAssertEqual(try queueNames(context), ["A", "B", "C", "H1", "H2"])
        XCTAssertEqual(try queueOrders(context), [0, 1, 2, 3, 4])
        XCTAssertEqual(result.summary.replacedCount, 0)
    }

    func test_addToEnd_twiceStacksFileAfterFile() throws {
        let context = container.mainContext
        seedWaiting(["A", "B"], context: context)
        _ = try ProgramImportService.importDocument(document(days: ["H1", "H2"]), context: context)
        _ = try ProgramImportService.importDocument(document(days: ["G1"]), context: context)

        XCTAssertEqual(try queueNames(context), ["A", "B", "H1", "H2", "G1"])
    }

    func test_addToEnd_defaultMode_withNoQueue_startsAtZero() throws {
        let context = container.mainContext
        _ = try ProgramImportService.importDocument(document(days: ["H1", "H2"]), context: context)
        XCTAssertEqual(try queueOrders(context), [0, 1])
    }

    // MARK: - Alert copy

    func test_prompt_oneWorkout_exactCopy() {
        let prompt = ProgramImportService.importPrompt(count: 1, upcoming: ["Legs"], fromPlan: true)
        XCTAssertEqual(prompt.title, "Add 1 workout from this file?")
        XCTAssertEqual(prompt.message, "This will replace your next workout: Legs. Everything after it stays in order.")
        XCTAssertEqual(prompt.replaceTitle, "Replace my next workout (Legs)")
        XCTAssertEqual(prompt.addTitle, "Add to the end of my plan")
        XCTAssertEqual(prompt.cancelTitle, "Cancel")
    }

    func test_prompt_threeWorkouts_exactCopy() {
        let prompt = ProgramImportService.importPrompt(count: 3, upcoming: ["Legs", "Push", "Pull"], fromPlan: true)
        XCTAssertEqual(prompt.title, "Add 3 workouts from this file?")
        XCTAssertEqual(
            prompt.message,
            "This will replace your next 3 workouts: Legs, Push, Pull. Everything after them stays in order."
        )
        XCTAssertEqual(prompt.replaceTitle, "Replace my next 3 workouts")
    }

    func test_prompt_moreThanRemaining_saysHowManyAreLeft() {
        let prompt = ProgramImportService.importPrompt(count: 3, upcoming: ["Legs", "Push"], fromPlan: true)
        XCTAssertEqual(prompt.title, "Add 3 workouts from this file?")
        XCTAssertEqual(
            prompt.message,
            "Your plan only has 2 workouts left. This will replace them: Legs, Push. Finished workouts in History are never changed."
        )
        XCTAssertEqual(prompt.replaceTitle, "Replace my next 3 workouts")
        let one = ProgramImportService.importPrompt(count: 2, upcoming: ["Legs"], fromPlan: true)
        XCTAssertTrue(one.message.hasPrefix("Your plan only has 1 workout left. This will replace it: Legs."), one.message)
    }

    func test_prompt_nothingPlanned_andLongList() {
        let none = ProgramImportService.importPrompt(count: 1, upcoming: [], fromPlan: false)
        XCTAssertEqual(none.message, "You have nothing planned yet, so this will be your next workout.")
        XCTAssertEqual(none.replaceTitle, "Replace my next workout")
        let names = (1...10).map { "D\($0)" }
        let long = ProgramImportService.importPrompt(count: 10, upcoming: names, fromPlan: true)
        XCTAssertTrue(long.message.contains("D8, and 2 more"), long.message)
        XCTAssertEqual(long.replaceTitle, "Replace my next 10 workouts")
    }

    func test_prompt_fromStore_usesWaitingWorkouts_withTheirWeekLabel() throws {
        let context = container.mainContext
        seedWaiting(["Legs", "Push", "Pull"], context: context)
        let waiting = PlannedBlockQueue.unusedSessions(in: try context.fetch(FetchDescriptor<WorkoutSession>()))
        waiting[0].track = .b
        try context.save()

        let prompt = ProgramImportService.importPrompt(for: document(days: ["H1", "H2"]), context: context)
        XCTAssertEqual(prompt.replacedNames, ["Legs B", "Push"])
        XCTAssertEqual(prompt.message, "This will replace your next 2 workouts: Legs B, Push. Everything after them stays in order.")
    }

    func test_prompt_fromStore_noPlan_usesNextSplitDays() throws {
        let context = container.mainContext
        DayTypeRegistry.shared.replaceDays(names: ["Push", "Pull", "Legs"], context: context)
        let prompt = ProgramImportService.importPrompt(for: document(days: ["H1"]), context: context)
        XCTAssertEqual(prompt.replacedNames.count, 1)
        XCTAssertTrue(["Push", "Pull", "Legs"].contains(prompt.replacedNames[0]))
        XCTAssertEqual(prompt.replaceTitle, "Replace my next workout (\(prompt.replacedNames[0]))")
    }

    func test_upcomingSplitDays_walksTheCycleFromWhatTodayWouldSuggest() {
        let cycle: [DayType] = [.push, .pull, .legs]
        let stamps = [SplitScheduleLogic.SessionStamp(dayName: "Legs", date: Date(timeIntervalSince1970: 1_700_000_000))]
        let names = ProgramImportService.upcomingSplitDays(
            count: 4, orderedDays: cycle, stamps: stamps, mode: .rolling, carryoverDayNames: []
        )
        XCTAssertEqual(names, ["Push", "Pull", "Legs", "Push"])
        XCTAssertEqual(
            ProgramImportService.upcomingSplitDays(
                count: 1, orderedDays: [], stamps: [], mode: .rolling, carryoverDayNames: []
            ),
            []
        )
    }

    func test_removedAlertCopy_isGone() throws {
        let source = try CheckedSource.text("RockLog/Services/ProgramImportService.swift")
        for gone in ["Start this block today", "Replace upcoming planned days", "Also change your weekly days?", "Use these days"] {
            XCTAssertFalse(source.contains(gone), gone)
        }
    }

    // MARK: - Fixtures

    private func queue(_ context: ModelContext) throws -> [WorkoutSession] {
        PlannedBlockQueue.unusedSessions(in: try context.fetch(FetchDescriptor<WorkoutSession>()))
    }

    private func queueNames(_ context: ModelContext) throws -> [String] {
        try queue(context).map { $0.day.rawValue }
    }

    private func queueOrders(_ context: ModelContext) throws -> [Int] {
        try queue(context).map(\.planOrder)
    }

    private func seedWaiting(_ names: [String], context: ModelContext, startingAt first: Int = 0) {
        for (offset, name) in names.enumerated() {
            let session = WorkoutSession(
                dayType: DayType(rawValue: name),
                date: Date(timeIntervalSince1970: 1_800_000_000 + Double(offset) * 86_400),
                rotationTrack: .every
            )
            session.isCompleted = false
            session.planStatus = .planned
            session.planOrder = first + offset
            context.insert(session)
        }
        try? context.save()
    }

    @discardableResult
    private func seedCompleted(_ name: String, context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(
            dayType: DayType(rawValue: name),
            date: Date(timeIntervalSince1970: 1_700_000_000),
            rotationTrack: .a
        )
        session.isCompleted = true
        context.insert(session)
        let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
        record.session = session
        context.insert(record)
        session.exerciseRecords = [record]
        let set = SetRecord(setNumber: 1, weightLbs: 100, reps: 5)
        set.exerciseRecord = record
        context.insert(set)
        record.sets = [set]
        try? context.save()
        return session
    }

    private func document(days: [String], firstDate: Date = Date(timeIntervalSince1970: 1_900_000_000)) -> ProgramDocument {
        let sessions: [ProgramSessionPayload] = days.enumerated().map { offset, day in
            ProgramSessionPayload(
                id: UUID(),
                date: firstDate.addingTimeInterval(Double(offset) * 86_400),
                dayType: day,
                rotationTrack: nil,
                notes: nil,
                exercises: [
                    ProgramExercisePayload(
                        id: UUID(),
                        name: "Demo \(day) Lift",
                        muscleGroup: "Quads",
                        trainingMode: "Strength",
                        notes: nil,
                        sets: [
                            ProgramSetPayload(setNumber: 1, weightLbs: 100, reps: 8, isWarmup: false, isEachSide: false, isAssisted: false),
                        ]
                    ),
                ]
            )
        }
        return ProgramDocument(
            format: ProgramFormat.formatName,
            schemaVersion: ProgramFormat.schemaVersion,
            exportedAt: Date(timeIntervalSince1970: 1_775_000_000),
            block: ProgramBlockPayload(
                id: UUID(),
                name: "Demo Hotel Block",
                notes: "Synthetic fixture.",
                startDate: firstDate,
                sessions: sessions
            )
        )
    }
}

/// Reads a repo source file for a guard test. The simulator on Xcode Cloud
/// cannot see the checkout, so the same file is also copied into the test bundle.
enum CheckedSource {
    static func text(_ repoRelative: String, testFile: String = #filePath) throws -> String {
        var directory = URL(fileURLWithPath: testFile).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = directory.appendingPathComponent(repoRelative)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return try String(contentsOf: candidate, encoding: .utf8)
            }
            directory.deleteLastPathComponent()
        }
        let name = (repoRelative as NSString).lastPathComponent
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        if let bundled = Bundle(for: ProgramImportReplaceTests.self).url(forResource: base, withExtension: ext) {
            return try String(contentsOf: bundled, encoding: .utf8)
        }
        throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: repoRelative])
    }
}

//  History → Export (Lee t365u, Nov 30 2026): all history, or only workouts not
//  exported yet, as the RockCoach file (rocklog.coach.batch / .session v1).
//  Synthetic fixtures only — no personal workout history.

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class HistoryExportTests: RockLogStoreTestCase {
    private let keys = [CoachShareLedger.historyIDsKey, CoachShareLedger.idsKey]

    override func setUpWithError() throws {
        try super.setUpWithError()
        MassUnitPreferences.useIsolatedUnit(.pounds)
        keys.forEach { AppDefaults.local.removeObject(forKey: $0) }
    }

    override func tearDown() {
        keys.forEach { AppDefaults.local.removeObject(forKey: $0) }
        super.tearDown()
    }

    func test_allHistory_exportsEveryLoggedWorkout_withSetDetail() throws {
        let older = try insertSession(day: .legs, daysAgo: 9, notes: "Synthetic knee felt fine", effort: 8)
        let newer = try insertSession(day: .push, daysAgo: 2)
        _ = try insertSession(day: .pull, daysAgo: 1, sets: 0)          // no logged sets
        _ = try insertSession(day: .arms, daysAgo: 0, completed: false)  // still open

        let package = try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: false)
        XCTAssertEqual(package.sessionIDs, [older.id, newer.id])
        XCTAssertEqual(package.url.pathExtension, "rocklogcoach")
        guard case .batch(let batch) = try CoachSessionCodec.decodeFile(Data(contentsOf: package.url)) else {
            return XCTFail("two or more workouts must be rocklog.coach.batch")
        }
        XCTAssertEqual(batch.sessions.map(\.id), [older.id, newer.id])
        let first = batch.sessions[0]
        XCTAssertEqual(first.dayType, DayType.legs.rawValue)
        XCTAssertEqual(first.notes, "Synthetic knee felt fine")
        XCTAssertEqual(first.effortRating, 8)
        let lift = try XCTUnwrap(first.exercises.first)
        XCTAssertEqual(lift.name, "Demo Split Squat")
        XCTAssertEqual(lift.notes, "Synthetic lift note")
        XCTAssertEqual(lift.sets.map(\.weightLbs), [100, 105, 110])
        XCTAssertEqual(lift.sets.map(\.reps), [8, 8, 8])
        XCTAssertEqual(lift.sets.map(\.isEachSide), [true, true, true])
        XCTAssertEqual(lift.sets.first?.isAssisted, false)
        XCTAssertNotNil(lift.sets.first?.completedAt)
        XCTAssertTrue(CoachShareLedger.ids(forKey: CoachShareLedger.historyIDsKey).isEmpty, "Writing alone must not move the marker")
    }

    func test_exportFile_declaresFormatAndVersion() throws {
        _ = try insertSession(day: .legs, daysAgo: 3)
        _ = try insertSession(day: .push, daysAgo: 1)
        let data = try Data(contentsOf: CoachExportService.writeHistoryPackage(from: completed(), onlyNew: false).url)
        let envelope = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(envelope["format"] as? String, "rocklog.interchange")
        XCTAssertEqual(envelope["kind"] as? String, "coach.batch")
        let payload = try XCTUnwrap(envelope["payload"] as? [String: Any])
        XCTAssertEqual(payload["format"] as? String, CoachFormat.batchFormatName)
        XCTAssertEqual(payload["schemaVersion"] as? Int, CoachFormat.batchSchemaVersion)
    }

    func test_newSinceLastExport_movesOnlyAfterACompletedShare() throws {
        let a = try insertSession(day: .legs, daysAgo: 5)
        let b = try insertSession(day: .push, daysAgo: 3)
        let key = CoachShareLedger.historyIDsKey

        let first = try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: true)
        XCTAssertEqual(first.sessionIDs, [a.id, b.id])
        CoachExportService.finishShare(first, completed: false, ledgerKey: key)   // cancelled
        XCTAssertEqual(try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: true).sessionIDs, [a.id, b.id])

        CoachExportService.finishShare(first, completed: true, ledgerKey: key)
        XCTAssertThrowsError(try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: true)) { error in
            XCTAssertEqual(error.localizedDescription,
                           "Nothing new since your last export. Choose All history to export everything again.")
        }
        XCTAssertTrue(CoachShareLedger.sharedIDs.isEmpty, "History export must not mark RockCoach sends")

        let c = try insertSession(day: .pull, daysAgo: 0)
        let next = try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: true)
        XCTAssertEqual(next.sessionIDs, [c.id])
        guard case .session = try CoachSessionCodec.decodeFile(Data(contentsOf: next.url)) else {
            return XCTFail("one new workout stays rocklog.coach.session")
        }
        XCTAssertEqual(try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: false).sessionIDs.count, 3)
    }

    func test_emptyHistory_saysSoForBothChoices() throws {
        _ = try insertSession(day: .arms, daysAgo: 0, completed: false)
        for onlyNew in [false, true] {
            XCTAssertThrowsError(try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: onlyNew)) { error in
                XCTAssertEqual(error.localizedDescription, "No finished workouts to export yet.")
            }
        }
    }

    func test_largeHistory_twelveHundredWorkouts() throws {
        let context = container.mainContext
        let lifts = (0..<5).map { Exercise.make(name: "Demo Lift \($0)", dayType: .legs, muscleGroup: "Quads", sortOrder: $0) }
        lifts.forEach(context.insert)
        for index in 0..<1_200 {
            let session = WorkoutSession(dayType: .legs, date: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 86_400))
            session.isCompleted = true
            context.insert(session)
            for (order, lift) in lifts.enumerated() {
                let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: order)
                record.exercise = lift
                record.session = session
                context.insert(record)
                for number in 1...4 {
                    let set = SetRecord(setNumber: number, weightLbs: order == 0 ? 10_000 : 2.5 * Double(number), reps: 100)
                    set.exerciseRecord = record
                    context.insert(set)
                }
            }
        }
        try context.save()

        let start = Date()
        let package = try CoachExportService.writeHistoryPackage(from: completed(), onlyNew: false)
        let seconds = Date().timeIntervalSince(start)
        print("[HISTORY-EXPORT-TIME] 1200 workouts x 5 lifts x 4 sets: \(String(format: "%.2f", seconds)) s")
        XCTAssertLessThan(seconds, 30)
        guard case .batch(let batch) = try CoachSessionCodec.decodeFile(Data(contentsOf: package.url)) else {
            return XCTFail("expected a batch")
        }
        XCTAssertEqual(batch.sessions.count, 1_200)
        XCTAssertEqual(batch.sessions.map { $0.exercises.count }, Array(repeating: 5, count: 1_200))
        let heavy = try XCTUnwrap(batch.sessions.last?.exercises.first { $0.name == "Demo Lift 0" })
        XCTAssertEqual(heavy.sets.map(\.weightLbs), [10_000, 10_000, 10_000, 10_000])
        XCTAssertEqual(heavy.sets.map(\.reps), [100, 100, 100, 100])
    }

    // MARK: - Synthetic helpers

    private func completed() throws -> [WorkoutSession] {
        try container.mainContext.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.isCompleted == true }))
    }

    @discardableResult
    private func insertSession(
        day: DayType, daysAgo: Int, sets: Int = 3, completed: Bool = true,
        notes: String = "", effort: Int? = nil
    ) throws -> WorkoutSession {
        let context = container.mainContext
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        let lift = Exercise.make(name: "Demo Split Squat", dayType: day, muscleGroup: "Quads", sortOrder: 0)
        let session = WorkoutSession(dayType: day, date: date)
        session.isCompleted = completed
        session.notes = notes
        session.effortRating = effort
        let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
        record.exercise = lift
        record.session = session
        record.notes = "Synthetic lift note"
        context.insert(lift)
        context.insert(session)
        context.insert(record)
        for number in 0..<sets {
            let set = SetRecord(setNumber: number + 1, weightLbs: 100 + Double(number) * 5, reps: 8, isEachSide: true)
            set.exerciseRecord = record
            context.insert(set)
        }
        try context.save()
        return session
    }
}

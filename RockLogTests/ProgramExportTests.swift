//  Programs → Export planned workouts (Lee t362u, Nov 30 2026). The file is
//  rocklog.program v1 with weightIncrementLbs, the same file import reads.
//  Synthetic fixtures only — no personal workout history.

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class ProgramExportTests: RockLogStoreTestCase {

    override func setUpWithError() throws {
        try super.setUpWithError()
        MassUnitPreferences.useIsolatedUnit(.pounds)
    }

    func test_exportFile_roundTripsIntoASecondPhone() throws {
        let source = document(sessions: [
            session("Lower", track: "A", lifts: [
                lift("Demo Leg Extension", sets: [45, 60], increment: 15),
                lift("Demo Split Squat", sets: [25], eachSide: true),
            ]),
            session("Upper", track: "B", lifts: [lift("Demo Assisted Pull-up", sets: [40], assisted: true)]),
        ])
        _ = try ProgramImportService.importDocument(source, context: container.mainContext)

        let url = try ProgramExportService.writeLatestFile(context: container.mainContext)
        XCTAssertEqual(url.pathExtension, ProgramFormat.pathExtension)
        let exported = try ProgramCodec.decode(try Data(contentsOf: url))
        XCTAssertEqual(exported.block.name, "Synthetic Export Block")
        XCTAssertEqual(exported.block.sessions.map(\.dayType), ["Lower", "Upper"])
        XCTAssertEqual(exported.block.sessions.map(\.rotationTrack), ["A", "B"])
        let lifts = exported.block.sessions.flatMap(\.exercises)
        XCTAssertEqual(lifts.map(\.name), ["Demo Leg Extension", "Demo Split Squat", "Demo Assisted Pull-up"])
        XCTAssertEqual(lifts.map(\.weightIncrementLbs), [15, nil, nil])
        XCTAssertEqual(lifts.map { $0.sets.map(\.weightLbs) }, [[45, 60], [25], [40]])
        XCTAssertEqual(lifts[1].sets[0].isEachSide, true)
        XCTAssertEqual(lifts[2].sets[0].isAssisted, true)

        try openSecondaryContainer()
        let other = try XCTUnwrap(secondaryContainer).mainContext
        let again = try ProgramImportService.importDocument(exported, context: other)
        XCTAssertEqual(again.summary.sessionCount, 2)
        XCTAssertEqual(again.summary.machineStepsSet, 1)
        let leg = try XCTUnwrap(try other.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Demo Leg Extension" })
        XCTAssertEqual(StackProfileStore.resolved(exerciseID: leg.id, in: other)?.step, 15)
    }

    func test_exportFile_declaresFormatAndVersion() throws {
        _ = try ProgramImportService.importDocument(
            document(sessions: [session("Push", track: "A", lifts: [lift("Demo Press", sets: [95])])]),
            context: container.mainContext
        )
        let data = try Data(contentsOf: try ProgramExportService.writeLatestFile(context: container.mainContext))
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["format"] as? String, "rocklog.program")
        XCTAssertEqual(json["schemaVersion"] as? Int, ProgramFormat.schemaVersion)
        XCTAssertEqual(json["schemaVersion"] as? Int, 1)
        XCTAssertEqual(json["weightUnit"] as? String, "lb")
        XCTAssertNotNil(json["exportedAt"] as? String)
        guard case .program = try IncomingRockLogFile.parse(data) else {
            return XCTFail("Import must read the exported file as planned workouts")
        }
    }

    func test_export_withNoPlan_saysSoAndSkipsEmptyBlocks() throws {
        let context = container.mainContext
        XCTAssertThrowsError(try ProgramExportService.writeLatestFile(context: context)) { error in
            XCTAssertTrue(error is ProgramExportService.NothingToExport)
            XCTAssertEqual(error.localizedDescription, "No planned workouts to export yet. Add a plan first.")
        }
        let empty = TrainingBlock(name: "Synthetic Empty Block", startDate: .now)
        context.insert(empty)
        try context.save()
        XCTAssertNil(ProgramExportService.document(blockID: empty.id, context: context))
        XCTAssertThrowsError(try ProgramExportService.writeLatestFile(context: context))

        // A newer empty block does not hide the older plan.
        _ = try ProgramImportService.importDocument(
            document(sessions: [session("Legs", track: "A", lifts: [lift("Demo Squat", sets: [135])])]),
            context: context
        )
        empty.importedAt = .now.addingTimeInterval(3600)
        try context.save()
        let exported = try ProgramCodec.decode(try Data(contentsOf: try ProgramExportService.writeLatestFile(context: context)))
        XCTAssertEqual(exported.block.name, "Synthetic Export Block")
    }

    func test_export_keepsLimitValuesAndALargePlan() throws {
        let heavy = lift("Demo Sled Push", sets: [ProgramLimits.maxWeightLbs], reps: ProgramLimits.maxReps, increment: 100)
        let sessions = (0..<60).map { index in
            session("Day \(index % 4)", track: index.isMultiple(of: 2) ? "A" : "B",
                    lifts: [heavy] + (0..<7).map { lift("Demo Lift \($0)", sets: [0, 2.5, 997.5, 5000]) })
        }
        _ = try ProgramImportService.importDocument(document(sessions: sessions), context: container.mainContext)

        let data = try Data(contentsOf: try ProgramExportService.writeLatestFile(context: container.mainContext))
        XCTAssertLessThan(data.count, ProgramLimits.maxFileBytes)
        let exported = try ProgramCodec.decode(data)
        XCTAssertEqual(exported.block.sessions.count, 60)
        XCTAssertEqual(exported.block.sessions.map { $0.exercises.count }, Array(repeating: 8, count: 60))
        let sled = try XCTUnwrap(exported.block.sessions.last?.exercises.first)
        XCTAssertEqual(sled.sets.map(\.weightLbs), [10_000])
        XCTAssertEqual(sled.sets.map(\.reps), [100])
        XCTAssertEqual(sled.weightIncrementLbs, 100)
        XCTAssertEqual(exported.block.sessions[0].exercises[1].sets.map(\.weightLbs), [0, 2.5, 997.5, 5000])
    }

    // MARK: - Synthetic helpers

    private func lift(
        _ name: String, sets: [Double], reps: Int = 8, increment: Double? = nil,
        eachSide: Bool = false, assisted: Bool = false
    ) -> ProgramExercisePayload {
        ProgramExercisePayload(
            id: UUID(), name: name, muscleGroup: "Quads", trainingMode: "Strength", notes: nil,
            sets: sets.enumerated().map {
                ProgramSetPayload(setNumber: $0.offset + 1, weightLbs: $0.element, reps: reps, isWarmup: nil,
                                  isEachSide: eachSide ? true : nil, isAssisted: assisted ? true : nil)
            },
            weightIncrementLbs: increment
        )
    }

    private var day0: Date { Calendar.current.startOfDay(for: .now).addingTimeInterval(86_400 * 3) }

    private func session(_ day: String, track: String, lifts: [ProgramExercisePayload]) -> ProgramSessionPayload {
        ProgramSessionPayload(id: UUID(), date: day0, dayType: day, rotationTrack: track, notes: nil, exercises: lifts)
    }

    private func document(sessions: [ProgramSessionPayload]) -> ProgramDocument {
        var dated = sessions
        for index in dated.indices { dated[index].date = day0.addingTimeInterval(Double(index) * 86_400) }
        return ProgramDocument(
            format: ProgramFormat.formatName, schemaVersion: ProgramFormat.schemaVersion, exportedAt: day0,
            weightUnit: "lb",
            block: ProgramBlockPayload(id: UUID(), name: "Synthetic Export Block", notes: nil, startDate: day0, sessions: dated)
        )
    }
}

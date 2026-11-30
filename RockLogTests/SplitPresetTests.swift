//
//  SplitPresetTests.swift
//  RockLogTests
//

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class SplitPresetTests: RockLogStoreTestCase {

    override func setUp() async throws {
        try await super.setUp()
        let defaults = AppDefaults.local
        let standard = UserDefaults.standard
        let kvs = NSUbiquitousKeyValueStore.default
        for key in [
            SeedData.hasConfiguredSplitKey,
            SeedData.preferredSplitPresetKey,
            SeedData.splitSnapshotKey,
            SeedData.dayPlanSnapshotKey,
            SeedData.hasSeededExercisesKey,
            SeedData.strippedUnusedStarterExtrasKey,
        ] {
            defaults.removeObject(forKey: key)
            standard.removeObject(forKey: key)
            kvs.removeObject(forKey: key)
        }
    }

    func test_allCases_includesDeskResetAndKeepsTheOriginalFour() {
        XCTAssertEqual(SplitPreset.allCases.map(\.rawValue), [
            "Bro Split",
            "Push / Pull / Legs",
            "PPL + Posterior",
            "Upper / Lower",
            "Desk Reset",
        ])
    }

    func test_approvedWording_isExact() {
        XCTAssertEqual(SplitPreset.broSplit.bestFor, "Best for gym regulars who want bigger arms")
        XCTAssertEqual(SplitPreset.broSplit.summary, "Simple 3-day rotation with extra arm work")
        XCTAssertEqual(SplitPreset.pushPullLegs.bestFor, "Best for building muscle all over")
        XCTAssertEqual(SplitPreset.pushPullLegs.summary, "Balanced growth, flexible 3\u{2013}6 days a week")
        XCTAssertEqual(SplitPreset.pplPosterior.bestFor, "Best for athletes and runners")
        XCTAssertEqual(SplitPreset.pplPosterior.summary, "Extra glute and hamstring power")
        XCTAssertEqual(SplitPreset.upperLower.bestFor, "Best for beginners and busy schedules")
        XCTAssertEqual(SplitPreset.upperLower.summary, "Hits everything twice a week")
        XCTAssertEqual(SplitPreset.deskReset.bestFor, "Best for office workers")
        XCTAssertEqual(SplitPreset.deskReset.summary, "Balanced strength with extra back, glute and hip work")
    }

    func test_deskReset_daysAndStarterLifts() throws {
        let context = container.mainContext
        SeedData.seedIfNeeded(context: context)
        DayTypeRegistry.shared.applyPreset(.deskReset, context: context, includeStarters: true)

        let days = ((try? context.fetch(
            FetchDescriptor<SplitDay>(sortBy: [SortDescriptor(\.sortOrder)])
        )) ?? []).map(\.name)
        XCTAssertEqual(days, ["Lower", "Upper", "Full Body"])

        XCTAssertEqual(lifts(on: .lower, context: context), [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ])
        XCTAssertEqual(lifts(on: .upper, context: context), [
            "Dumbbell Bench Press",
            "Lat Pulldown",
            "Seated Cable Row",
            "Face Pull",
            "Overhead Press",
        ])
        XCTAssertEqual(lifts(on: .fullBody, context: context), [
            "Hip Thrust",
            "Dumbbell Bench Press",
            "Seated Cable Row",
            "Back Extension",
        ])
    }

    func test_deskReset_everyStarterLiftIsInTheCatalog() {
        let catalog = Set(SeedData.exerciseCatalog.map(\.name))
        let plans = SplitPreset.deskReset.starterDayPlanOverrides
        XCTAssertFalse(plans.isEmpty)
        for (day, lifts) in plans {
            for lift in lifts {
                XCTAssertTrue(catalog.contains(lift), "\(lift) is not in the catalog (\(day))")
            }
        }
    }

    func test_otherPresets_daysAndStartersUnchanged() throws {
        XCTAssertEqual(SplitPreset.broSplit.definitions.map(\.name), ["Arms", "Legs", "Full Body"])
        XCTAssertEqual(SplitPreset.pushPullLegs.definitions.map(\.name), ["Push", "Pull", "Legs"])
        XCTAssertEqual(SplitPreset.pplPosterior.definitions.map(\.name), ["Push", "Pull", "Legs", "Posterior Chain"])
        XCTAssertEqual(SplitPreset.upperLower.definitions.map(\.name), ["Upper", "Lower", "Full Body"])
        XCTAssertTrue(SplitPreset.broSplit.starterDayPlanOverrides.isEmpty)
        XCTAssertTrue(SplitPreset.pushPullLegs.starterDayPlanOverrides.isEmpty)
        XCTAssertTrue(SplitPreset.pplPosterior.starterDayPlanOverrides.isEmpty)
        XCTAssertTrue(SplitPreset.upperLower.starterDayPlanOverrides.isEmpty)

        let context = container.mainContext
        SeedData.seedIfNeeded(context: context)

        applyFresh(.broSplit, context: context)
        XCTAssertEqual(lifts(on: .fullBody, context: context), [
            "Goblet Squat",
            "Dumbbell Bench Press",
            "Seated Cable Row",
            "Overhead Press",
        ])
        XCTAssertEqual(lifts(on: .arms, context: context), [
            "Biceps Curl",
            "Triceps Pushdown",
            "Hammer Curl",
            "Lateral Raise",
        ])

        applyFresh(.pushPullLegs, context: context)
        XCTAssertEqual(lifts(on: .push, context: context), [
            "Dumbbell Bench Press",
            "Overhead Press",
            "Lateral Raise",
            "Triceps Pushdown",
        ])
        XCTAssertEqual(lifts(on: .pull, context: context), [
            "Lat Pulldown",
            "Seated Cable Row",
            "Face Pull",
            "Dumbbell Curl",
        ])
        XCTAssertEqual(lifts(on: .legs, context: context), [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ])

        applyFresh(.pplPosterior, context: context)
        XCTAssertEqual(lifts(on: .posteriorChain, context: context), [
            "Romanian Deadlift",
            "Hip Thrust",
            "Lying Hamstring Curl",
            "Back Extension",
        ])
        // Legs starters stay the shared template, not Desk Reset-only names.
        XCTAssertEqual(lifts(on: .legs, context: context), [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ])

        applyFresh(.upperLower, context: context)
        XCTAssertEqual(lifts(on: .upper, context: context), [
            "Dumbbell Bench Press",
            "Lat Pulldown",
            "Seated Cable Row",
            "Overhead Press",
            "Dumbbell Curl",
        ])
        XCTAssertEqual(lifts(on: .lower, context: context), [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ])
        XCTAssertEqual(lifts(on: .fullBody, context: context), [
            "Goblet Squat",
            "Dumbbell Bench Press",
            "Seated Cable Row",
            "Overhead Press",
        ])
        XCTAssertFalse(lifts(on: .upper, context: context).contains("Face Pull"))
        XCTAssertFalse(lifts(on: .fullBody, context: context).contains("Hip Thrust"))
        XCTAssertFalse(lifts(on: .fullBody, context: context).contains("Back Extension"))
    }


    private func applyFresh(_ preset: SplitPreset, context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        for exercise in all {
            exercise.setDayTypes([])
        }
        DayTypeRegistry.shared.applyPreset(preset, context: context, includeStarters: true)
    }

    private func lifts(on day: DayType, context: ModelContext) -> [String] {

        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        return all
            .filter { $0.belongs(to: day) }
            .sorted { $0.sortIndex(for: day) < $1.sortIndex(for: day) }
            .map(\.name)
    }
}

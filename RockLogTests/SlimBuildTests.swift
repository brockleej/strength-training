//
//  SlimBuildTests.swift
//  RockLogTests
//
//  Nov 29 slim build: the PR banner that replaced the full-screen fireworks,
//  and the settings that were fixed to one value and removed from the UI.
//  Synthetic data only.
//

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class SlimBuildTests: RockLogStoreTestCase {

    // MARK: - PR banner

    private func context(weight: Double = 120, reps: Int = 5, weightDelta: Double = 20) -> PRCelebrationContext {
        PRCelebrationContext(
            exerciseName: "Demo Bench",
            weight: weight,
            reps: reps,
            e1RM: E1RM.estimate(weightLbs: weight, reps: reps),
            previousWeight: 100,
            previousReps: 5,
            previousDateLabel: "2d ago",
            weightDelta: weightDelta
        )
    }

    func test_prBannerCopy_weightGain() {
        let ctx = context()
        XCTAssertEqual(PRBannerCopy.title(ctx), "New PR · Demo Bench")
        XCTAssertEqual(PRBannerCopy.detail(ctx), "120 lb × 5 · +20 lb")
        XCTAssertTrue(PRBannerCopy.accessibilityLabel(ctx).hasPrefix("Personal record. Demo Bench, 120 pounds for 5 reps."))
        XCTAssertGreaterThan(PRBannerCopy.visibleSeconds, 0)
    }

    func test_prBannerCopy_repPR_showsEstimated1RMGain() {
        let ctx = context(weight: 100, reps: 8, weightDelta: 0)
        XCTAssertTrue(PRBannerCopy.gain(ctx).hasSuffix("lb est. 1RM"), PRBannerCopy.gain(ctx))
        XCTAssertTrue(PRBannerCopy.gain(ctx).hasPrefix("+"))
    }

    /// Regression: a heavier set than the all-time best still raises the PR
    /// (the banner reads `pendingCelebration`), once per lift per session.
    func test_heavierSet_raisesPRBanner_oncePerLift() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Demo PR Lift", dayType: .push, isCustom: true)
        context.insert(lift)

        let past = WorkoutSession(dayType: .push, date: Date().addingTimeInterval(-2 * 86_400))
        past.isCompleted = true
        context.insert(past)
        let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
        record.exercise = lift
        record.session = past
        context.insert(record)
        past.exerciseRecords = [record]
        let set = SetRecord(setNumber: 1, weightLbs: 100, reps: 5)
        set.completedAt = past.date
        set.exerciseRecord = record
        context.insert(set)
        record.sets = [set]

        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()

        let viewModel = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        viewModel.activeSession = today

        viewModel.addSet(exercise: lift, weight: 100, reps: 5)
        XCTAssertNil(viewModel.pendingCelebration, "Matching the best is not a PR")

        viewModel.addSet(exercise: lift, weight: 120, reps: 5)
        let pr = try XCTUnwrap(viewModel.pendingCelebration, "A heavier set must raise the PR banner")
        XCTAssertEqual(PRBannerCopy.title(pr), "New PR · Demo PR Lift")
        XCTAssertEqual(pr.weightDelta, 20, accuracy: 0.001)

        viewModel.pendingCelebration = nil
        viewModel.addSet(exercise: lift, weight: 130, reps: 5)
        XCTAssertNil(viewModel.pendingCelebration, "One PR banner per lift per session")
    }
}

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

    // MARK: - Fixed settings

    func test_fixedSettings_useTheOldDefaults() {
        XCTAssertEqual(FixedSettings.setPrefillMode, .matchHistory)
        XCTAssertEqual(FixedSettings.startingWeight, .lastTime)
        XCTAssertEqual(FixedSettings.progressionAggressiveness, .moderate)
        XCTAssertFalse(FixedSettings.restTapAtTen)
        XCTAssertEqual(FixedSettings.colorScheme, .dark)
    }

    /// An old stored choice from before the cut is ignored.
    func test_fixedSettings_ignoreOldStoredChoices() throws {
        let defaults = UserDefaults.standard
        let keys = ["setPrefillMode", "startingWeightChoice", "progressionAggressiveness", "restTapAtTenSeconds", "appearanceChoice"]
        defer { keys.forEach { defaults.removeObject(forKey: $0) } }
        defaults.set("repeatLast", forKey: "setPrefillMode")
        defaults.set("suggested", forKey: "startingWeightChoice")
        defaults.set("conservative", forKey: "progressionAggressiveness")
        defaults.set(true, forKey: "restTapAtTenSeconds")
        defaults.set("light", forKey: "appearanceChoice")

        XCTAssertEqual(FixedSettings.setPrefillMode, .matchHistory)
        XCTAssertEqual(FixedSettings.startingWeight, .lastTime)
        XCTAssertEqual(FixedSettings.progressionAggressiveness, .moderate)
        XCTAssertFalse(RestAlertRuntime.tickContext(now: Date()).tapAtTenEnabled)

        // The view model asks progression with Moderate even with Conservative stored.
        let context = container.mainContext
        let lift = Exercise.make(name: "Demo Fixed Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        for daysAgo in [6, 4, 2] {
            let session = WorkoutSession(dayType: .push, date: Date().addingTimeInterval(Double(-daysAgo) * 86_400))
            session.isCompleted = true
            context.insert(session)
            let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
            record.exercise = lift
            record.session = session
            context.insert(record)
            session.exerciseRecords = [record]
            var sets: [SetRecord] = []
            for number in 1...3 {
                let set = SetRecord(setNumber: number, weightLbs: 100, reps: 8)
                set.completedAt = session.date.addingTimeInterval(Double(number) * 60)
                set.exerciseRecord = record
                context.insert(set)
                sets.append(set)
            }
            record.sets = sets
        }
        try context.save()
        let viewModel = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        let fromVM = viewModel.suggestion(for: lift, mode: .highWeightLowReps)
        let moderate = ProgressionService.suggestion(for: lift, mode: .highWeightLowReps, aggressiveness: .moderate, excludingSessionID: nil)
        XCTAssertNotNil(moderate, "Synthetic history gives a suggestion")
        XCTAssertEqual(fromVM?.targetWeight, moderate?.targetWeight)
        XCTAssertEqual(fromVM?.targetReps, moderate?.targetReps)
        XCTAssertEqual(fromVM?.basis, moderate?.basis)
    }

    /// With no plan, set 1 starts from last time (not the suggestion), and the
    /// next set follows last session's same set number.
    func test_fixedSettings_prefillAndStartingWeightBehaveAsDefaults() {
        let input = StartingWeight.Input(
            setNumber: 1,
            loggedCount: 0,
            plan: nil,
            lastTimeSameSet: nil,
            lastTimeBest: WeightReps(weight: 100, reps: 5),
            suggestion: WeightReps(weight: 105, reps: 5),
            sessionLast: nil,
            repeatLastSet: FixedSettings.setPrefillMode == .repeatLast,
            starting: FixedSettings.startingWeight,
            stack: nil,
            lastAtHome: false
        )
        XCTAssertEqual(StartingWeight.resolve(input).weight, 100, accuracy: 0.001)

        let prefill = FocusTargetLogic.prefill(
            suggestion: nil,
            recent: nil,
            lastBest: nil,
            sessionLast: FocusTargetLogic.SessionLastSet(weight: 135, reps: 5, isWarmup: false, isEachSide: false, isAssisted: false),
            historicalSet: FocusTargetLogic.SessionLastSet(weight: 225, reps: 5, isWarmup: false, isEachSide: false, isAssisted: false)
        )
        XCTAssertEqual(prefill.weight, 225, accuracy: 0.001, "Match last session by set number")
    }
}

//
//  SpeedPassLogicTests.swift
//  RockLogTests
//
//  Nov 29 speed pass: the faster lookups must give the same answers as the
//  old full-table ones. Synthetic data only.
//

import XCTest
import SwiftData
@testable import RockLog

@MainActor
final class SpeedPassLogicTests: RockLogStoreTestCase {

    override func tearDown() {
        AppDefaults.local.removeObject(forKey: GymLibrary.activeKey)
        super.tearDown()
    }

    private func finishedSession(_ lift: Exercise, daysAgo: Double, weight: Double, gym: UUID?, in context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(dayType: .push, date: Date().addingTimeInterval(-daysAgo * 86_400))
        session.isCompleted = true
        session.gymID = gym
        context.insert(session)
        let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
        record.exercise = lift
        record.session = session
        context.insert(record)
        session.exerciseRecords = [record]
        let set = SetRecord(setNumber: 1, weightLbs: weight, reps: 5)
        set.completedAt = session.date
        set.exerciseRecord = record
        context.insert(set)
        record.sets = [set]
        return session
    }

    // MARK: - Set 2 prefill (regression: opened at 0 lb x 10 after set 1)

    private func logLikeFocus(_ vm: WorkoutViewModel, _ lift: Exercise, weight: Double, reps: Int, offered: Double) {
        vm.addSet(exercise: lift, weight: weight, reps: reps, offeredWeight: offered)
        vm.applyCarry(
            exercise: lift, setNumber: 1, newWeight: weight, isWarmup: false,
            loggedTheOffer: MassMath.sameStoredPounds(weight, offered), repsOnly: false
        )
        vm.markCarryRowLogged(exercise: lift, setNumber: 1)
    }

    private func setTwoOpening(lastTimeBest: WeightReps?, sessionLast: WeightReps) -> StartingWeight.Result {
        StartingWeight.resolve(StartingWeight.Input(
            setNumber: 2, loggedCount: 1, plan: nil, lastTimeSameSet: nil,
            lastTimeBest: lastTimeBest, suggestion: nil, sessionLast: sessionLast,
            repeatLastSet: FixedSettings.setPrefillMode == .repeatLast,
            starting: FixedSettings.startingWeight, stack: nil
        ))
    }

    func test_setTwoPrefill_afterLoggingSetOne_isNeverZero_lastTimeHadOneSet() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Prefill One-Set Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        _ = finishedSession(lift, daysAgo: 2, weight: 100, gym: nil, in: context)
        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        vm.activeSession = today

        logLikeFocus(vm, lift, weight: 100, reps: 5, offered: 100)

        XCTAssertNil(vm.carriedOpening(for: lift, setNumber: 2),
                     "Set 2 has no plan and no last-time row; the 0 lb x 10 placeholder must not open it")
        let opening = setTwoOpening(lastTimeBest: WeightReps(weight: 100, reps: 5),
                                    sessionLast: WeightReps(weight: 100, reps: 5))
        XCTAssertEqual(opening.weight, 100)
        XCTAssertEqual(opening.reps, 5)
    }

    func test_setTwoPrefill_newLift_repeatsSetOne_notPlaceholderReps() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Prefill New Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        vm.activeSession = today

        logLikeFocus(vm, lift, weight: 135, reps: 8, offered: 0)

        XCTAssertNil(vm.carriedOpening(for: lift, setNumber: 2))
        let opening = setTwoOpening(lastTimeBest: nil, sessionLast: WeightReps(weight: 135, reps: 8))
        XCTAssertEqual(opening.weight, 135)
        XCTAssertEqual(opening.reps, 8)
    }

    func test_setTwoPrefill_lastTimeRowStillCarries() {
        let rows = [
            CarrySet(setNumber: 1, planWeight: 100, reps: 5, isWarmup: false, isLogged: true, displayWeight: 100),
            CarrySet(setNumber: 2, planWeight: 100, reps: 5, isWarmup: false, isLogged: false, displayWeight: 110),
            CarrySet(setNumber: 3, planWeight: 0, reps: 10, isWarmup: false, isLogged: false, displayWeight: 0, hasSource: false),
        ]
        XCTAssertEqual(SameWeightCarry.opening(rows: rows, setNumber: 2)?.displayWeight, 110)
        XCTAssertNil(SameWeightCarry.opening(rows: rows, setNumber: 1), "Logged rows never open")
        XCTAssertNil(SameWeightCarry.opening(rows: rows, setNumber: 3), "Placeholder rows never open")
    }

    // MARK: - Gym backfill (filtered fetch)

    func test_backfill_fillsOnlySessionsWithoutAGym() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Speed Backfill Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        let travel = Gym(name: "Travel Gym", sortOrder: 1)
        context.insert(travel)
        let old = finishedSession(lift, daysAgo: 3, weight: 100, gym: nil, in: context)
        old.gymName = ""
        let away = finishedSession(lift, daysAgo: 2, weight: 100, gym: travel.id, in: context)
        away.gymName = "Travel Gym"
        try context.save()

        let home = GymLibrary.ensureHome(in: context)
        XCTAssertEqual(old.gymID, home.id, "A session from before the gym field counts as Home")
        XCTAssertEqual(old.gymName, home.name)
        XCTAssertEqual(away.gymID, travel.id, "A session at another gym is left alone")
        XCTAssertEqual(away.gymName, "Travel Gym")
        XCTAssertFalse(GymLibrary.backfillEmptySessions(home: home, in: context), "Nothing left to fill")
        XCTAssertEqual(GymLibrary.ensureHome(in: context).id, home.id, "Home is stable")
    }

    // MARK: - Machine steps (per-lift fetch)

    /// The old code fetched every profile and let GymStackLookup pick. The new
    /// code fetches this lift's rows only. Same answer for every lift and gym.
    func test_stackResolved_matchesFullTableLookup() throws {
        let context = container.mainContext
        let home = GymLibrary.ensureHome(in: context)
        let travel = Gym(name: "Travel Gym", sortOrder: 1)
        context.insert(travel)
        var lifts: [Exercise] = []
        for i in 0..<5 {
            let lift = Exercise.make(name: "Speed Stack \(i)", dayType: .push, sortOrder: i, isCustom: true)
            context.insert(lift)
            lifts.append(lift)
        }
        func add(_ gym: UUID, _ lift: Exercise, step: Double, age: Double) {
            let p = MachineStackProfile(gymID: gym, exerciseID: lift.id)
            p.stepPounds = step
            p.updatedAt = Date().addingTimeInterval(-age)
            context.insert(p)
        }
        add(home.id, lifts[0], step: 5, age: 100)
        add(home.id, lifts[0], step: 10, age: 10)      // conflict: newer row wins
        add(travel.id, lifts[0], step: 2.5, age: 50)
        add(home.id, lifts[1], step: 7.5, age: 5)      // home only
        add(travel.id, lifts[2], step: 15, age: 5)     // travel only
        add(home.id, lifts[3], step: 0, age: 5)        // inactive row
        try context.save()

        func oldResolve(_ lift: Exercise) -> StackDefinition? {
            let gyms = (try? context.fetch(FetchDescriptor<Gym>())) ?? []
            let all = ((try? context.fetch(FetchDescriptor<MachineStackProfile>())) ?? []).map {
                StackCandidate(id: $0.id, gymID: $0.gymID, exerciseID: $0.exerciseID, updatedAt: $0.updatedAt, stack: $0.definition)
            }
            return GymStackLookup.resolve(
                exerciseID: lift.id,
                gymID: GymLibrary.activeID(in: context),
                homeGymID: gyms.first(where: \.isHome)?.id,
                profiles: all
            )
        }

        for active in [home, travel] {
            GymLibrary.select(active)
            for lift in lifts {
                XCTAssertEqual(
                    StackProfileStore.resolved(exerciseID: lift.id, in: context),
                    oldResolve(lift),
                    "\(lift.name) at \(active.name)"
                )
            }
        }
        GymLibrary.select(home)
        XCTAssertEqual(StackProfileStore.resolved(exerciseID: lifts[0].id, in: context)?.step, 10)
        GymLibrary.select(travel)
        XCTAssertEqual(StackProfileStore.resolved(exerciseID: lifts[1].id, in: context)?.step, 7.5, "Travel falls back to Home")
        XCTAssertNil(StackProfileStore.resolved(exerciseID: lifts[4].id, in: context))
    }

    // MARK: - History revision (when cached numbers may be stale)

    func test_historyRevision_ignoresTheOpenWorkout_countsEverythingElse() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Speed Rev Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        let past = finishedSession(lift, daysAgo: 3, weight: 100, gym: nil, in: context)
        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        vm.activeSession = today
        let revision = HistoryRevision.of(context)
        XCTAssertTrue(HistoryRevision.of(context) === revision, "One counter per context")
        let start = revision.value

        vm.addSet(exercise: lift, weight: 95, reps: 5)
        vm.addSet(exercise: lift, weight: 95, reps: 5)
        try context.save()
        XCTAssertEqual(revision.value, start, "Logging sets today leaves history numbers alone")

        let oldSet = try XCTUnwrap(past.exerciseRecordsArray.first?.setsArray.first)
        oldSet.weightLbs = 105
        try context.save()
        XCTAssertEqual(revision.value, start + 1, "Editing a past workout counts")

        context.insert(BodyMetricEntry(kind: .weight, value: 190, date: Date(), note: ""))
        try context.save()
        XCTAssertEqual(revision.value, start + 2, "A weigh-in counts")

        today.isCompleted = true
        try context.save()
        XCTAssertEqual(revision.value, start + 3, "Finishing the workout counts")

        lift.name = "Speed Rev Lift Renamed"
        try context.save()
        XCTAssertEqual(revision.value, start + 4, "Editing the lift itself counts")
    }

    // MARK: - Focus lookup cache

    func test_focusLookupCache_matchesDirectCalls_andRefreshesOnChange() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Speed Cache Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        let home = GymLibrary.ensureHome(in: context)
        _ = finishedSession(lift, daysAgo: 4, weight: 90, gym: home.id, in: context)
        _ = finishedSession(lift, daysAgo: 2, weight: 100, gym: home.id, in: context)
        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        vm.activeSession = today

        let cache = FocusLookupCache()
        cache.refreshIfNeeded(workoutVM: vm, exercise: lift)
        let direct = vm.historyRecord(for: lift, mode: vm.selectedMode)
        XCTAssertEqual(cache.history.record?.id, direct.record?.id)
        XCTAssertEqual(cache.history.usedHome, direct.usedHome)
        XCTAssertEqual(cache.stack, vm.stackDefinition(for: lift))
        XCTAssertEqual(cache.historyEntries(workoutVM: vm, exercise: lift).count, 1, "One older session besides the last")
        XCTAssertEqual(cache.computeCount, 1)

        cache.refreshIfNeeded(workoutVM: vm, exercise: lift)
        _ = cache.historyEntries(workoutVM: vm, exercise: lift)
        XCTAssertEqual(cache.computeCount, 1, "Repeat reads reuse the answer")

        vm.applyTypedStack(exercise: lift, step: 10)     // bumps the set epoch
        cache.refreshIfNeeded(workoutVM: vm, exercise: lift)
        XCTAssertEqual(cache.computeCount, 2)
        XCTAssertEqual(cache.stack?.step, 10, "A new machine step shows right away")

        vm.selectedMode = .lowWeightHighReps
        cache.refreshIfNeeded(workoutVM: vm, exercise: lift)
        XCTAssertEqual(cache.computeCount, 3)
        XCTAssertNil(cache.history.record, "No Endurance history")
    }

    // MARK: - Workout list row cache

    func test_listRowCache_reusesRowsUntilTheKeyChanges() {
        let cache = ExerciseListRowCache()
        let id = UUID()
        var key = ExerciseListRowCache.Key(exerciseID: id, mode: .highWeightLowReps, sessionID: UUID(), recordCount: 3, prefersAssist: false, bodyWeight: 180)
        let first = ExerciseListRowCache.RowData(targetWeight: 100, targetReps: 5, lastSessionSummary: "95×5", personalBestSummary: "100×5", hasHistory: true)
        XCTAssertEqual(cache.value(for: key) { first }, first)
        XCTAssertEqual(cache.value(for: key) { XCTFail("must reuse"); return first }, first)
        XCTAssertEqual(cache.computeCount, 1)
        key.recordCount = 4
        let second = ExerciseListRowCache.RowData(targetWeight: 105, targetReps: 5, lastSessionSummary: "100×5", personalBestSummary: "105×5", hasHistory: true)
        XCTAssertEqual(cache.value(for: key) { second }, second)
        key.prefersAssist = true
        _ = cache.value(for: key) { second }
        key.mode = .lowWeightHighReps
        _ = cache.value(for: key) { second }
        XCTAssertEqual(cache.computeCount, 4)
    }

    // MARK: - Log set

    func test_prBanner_firesOncePerLift_evenAfterTheEarlyExit() throws {
        let context = container.mainContext
        let lift = Exercise.make(name: "Speed PR Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        _ = finishedSession(lift, daysAgo: 2, weight: 100, gym: nil, in: context)
        let today = WorkoutSession(dayType: .push, date: Date())
        context.insert(today)
        try context.save()
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        vm.activeSession = today

        vm.addSet(exercise: lift, weight: 95, reps: 5)
        XCTAssertNil(vm.pendingCelebration)
        vm.addSet(exercise: lift, weight: 110, reps: 5)
        let pr = try XCTUnwrap(vm.pendingCelebration)
        XCTAssertEqual(pr.previousWeight, 100, accuracy: 0.001)
        XCTAssertEqual(pr.weightDelta, 10, accuracy: 0.001)
        vm.pendingCelebration = nil
        vm.addSet(exercise: lift, weight: 130, reps: 5)
        XCTAssertNil(vm.pendingCelebration, "One PR banner per lift per session")
        XCTAssertEqual(vm.currentRecord(for: lift)?.loggedSetsArray.count, 3, "Every set is still saved")
    }

    // MARK: - Weigh-ins (fetched once per lift)

    func test_progression_usesTheWeighInFromEachWorkoutsDay() throws {
        let context = container.mainContext
        let savedSetting = BodyWeightPreferences.pounds
        AppDefaults.local.removeObject(forKey: BodyWeightPreferences.poundsKey)
        defer { BodyWeightPreferences.pounds = savedSetting }
        let lift = Exercise.make(name: "Speed Added Lift", dayType: .push, isCustom: true)
        context.insert(lift)
        context.insert(BodyMetricEntry(kind: .weight, value: 180, date: Date().addingTimeInterval(-20 * 86_400), note: ""))
        context.insert(BodyMetricEntry(kind: .weight, value: 200, date: Date().addingTimeInterval(-6 * 86_400), note: ""))
        for (days, added) in [(12.0, 20.0), (4.0, 20.0)] {
            let session = finishedSession(lift, daysAgo: days, weight: added, gym: nil, in: context)
            let set = try XCTUnwrap(session.exerciseRecordsArray.first?.setsArray.first)
            set.loadModeRaw = LoadMode.added.rawValue
        }
        try context.save()

        let avg = try XCTUnwrap(ProgressionService.recentAverage(for: lift, mode: .highWeightLowReps))
        XCTAssertEqual(avg.sessionCount, 2)
        // 180+20 twelve days ago, 200+20 four days ago: both weigh-ins still apply.
        XCTAssertGreaterThanOrEqual(avg.weight, 195)
        XCTAssertLessThanOrEqual(avg.weight, 225)
    }

    // MARK: - Gym pass barcode (shared Core Image context)

    func test_barcode_sharedContextRendersRepeatably() throws {
        for symbology in [BarcodeSymbology.qr, .code128, .pdf417, .aztec] {
            let first = try XCTUnwrap(BarcodeImageGenerator.image(from: "RL-12345678", symbology: symbology), "\(symbology)")
            let second = try XCTUnwrap(BarcodeImageGenerator.image(from: "RL-12345678", symbology: symbology))
            XCTAssertEqual(first.size, second.size, "\(symbology)")
            XCTAssertGreaterThan(first.size.width, 0)
            XCTAssertEqual(first.pngData(), second.pngData(), "Same code, same picture (\(symbology))")
        }
        XCTAssertNil(BarcodeImageGenerator.image(from: "  ", symbology: .qr))
    }

    // MARK: - History all-time bests (cached per save)

    func test_historyBests_matchDirectScan_andRefreshAfterASave() throws {
        let context = container.mainContext
        let a = Exercise.make(name: "Speed Hist A", dayType: .push, isCustom: true)
        let b = Exercise.make(name: "Speed Hist B", dayType: .push, sortOrder: 1, isCustom: true)
        context.insert(a); context.insert(b)
        let s1 = finishedSession(a, daysAgo: 9, weight: 100, gym: nil, in: context)
        let s2 = finishedSession(b, daysAgo: 5, weight: 60, gym: nil, in: context)
        let s3 = finishedSession(a, daysAgo: 1, weight: 120, gym: nil, in: context)
        let warm = SetRecord(setNumber: 0, weightLbs: 300, reps: 5)
        warm.isWarmup = true
        warm.exerciseRecord = s3.exerciseRecordsArray.first
        context.insert(warm)
        try context.save()

        let vm = HistoryViewModel(modelContext: context)
        let sessions = [s3, s2, s1]
        let bests = vm.allTimeBests(for: sessions)
        XCTAssertEqual(bests, SessionMath.allTimeBestE1RMs(across: sessions))
        XCTAssertEqual(bests.count, 2)
        _ = vm.allTimeBests(for: sessions)
        XCTAssertEqual(vm.bestsComputeCount, 1, "Redraws reuse the answer")

        XCTAssertEqual(vm.allTimeBests(for: [s3, s1]), SessionMath.allTimeBestE1RMs(across: [s3, s1]))
        XCTAssertEqual(vm.bestsComputeCount, 2, "A different list recomputes")

        let set = try XCTUnwrap(s1.exerciseRecordsArray.first?.setsArray.first)
        set.weightLbs = 200
        try context.save()   // the real save notification bumps the stamp
        let after = vm.allTimeBests(for: [s3, s1])
        XCTAssertEqual(vm.bestsComputeCount, 3, "An edited set recomputes")
        XCTAssertEqual(after, SessionMath.allTimeBestE1RMs(across: [s3, s1]))
        XCTAssertGreaterThan(after[a.id] ?? 0, bests[a.id] ?? 0)
    }
}

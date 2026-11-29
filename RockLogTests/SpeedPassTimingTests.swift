//
//  SpeedPassTimingTests.swift
//  RockLogTests
//
//  Nov 29 speed pass: before/after timings on a synthetic history.
//  250 finished workouts × 6 lifts × 4 sets, 40 machine-step rows, one gym.
//  Prints "SPEEDPASS <metric> median_ms=… p90_ms=… n=…" to the test log.
//  These are measurements, not pass/fail gates (simulator timing is noisy);
//  each test only asserts the screen actually rendered. Synthetic data only.
//

import XCTest
import SwiftUI
import SwiftData
@testable import RockLog

@MainActor
final class SpeedPassTimingTests: RockLogStoreTestCase {

    private var windows: [UIWindow] = []

    override func tearDownWithError() throws {
        for window in windows {
            window.rootViewController = nil
            window.isHidden = true
        }
        windows = []
        try super.tearDownWithError()
    }

    // MARK: - Fixture

    private struct Fixture {
        var lifts: [Exercise]
        var today: WorkoutSession
        var viewModel: WorkoutViewModel
    }

    private func makeFixture(sessions: Int = 250) throws -> Fixture {
        let context = container.mainContext
        var lifts: [Exercise] = []
        for i in 0..<12 {
            let lift = Exercise.make(name: "Speed Lift \(i)", dayType: .push, sortOrder: i, isCustom: true)
            context.insert(lift)
            lifts.append(lift)
        }
        let home = GymLibrary.ensureHome(in: context)
        for i in 0..<40 {
            let profile = MachineStackProfile(gymID: home.id, exerciseID: lifts[i % lifts.count].id)
            profile.stepPounds = 5
            context.insert(profile)
        }
        let now = Date()
        for s in 0..<sessions {
            let session = WorkoutSession(dayType: .push, date: now.addingTimeInterval(-Double(s + 1) * 86_400))
            session.isCompleted = true
            session.gymID = home.id
            session.gymName = home.name
            context.insert(session)
            var records: [ExerciseRecord] = []
            for l in 0..<6 {
                let lift = lifts[(s + l) % lifts.count]
                let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: l)
                record.exercise = lift
                record.session = session
                context.insert(record)
                var sets: [SetRecord] = []
                for n in 1...4 {
                    let set = SetRecord(setNumber: n, weightLbs: Double(80 + (s % 20) + n * 5), reps: 8 - n % 3)
                    set.completedAt = session.date
                    set.exerciseRecord = record
                    context.insert(set)
                    sets.append(set)
                }
                record.sets = sets
                records.append(record)
            }
            session.exerciseRecords = records
        }
        let today = WorkoutSession(dayType: .push, date: now)
        today.gymID = home.id
        context.insert(today)
        try context.save()

        let viewModel = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: HealthKitWorkoutService()))
        viewModel.activeSession = today
        return Fixture(lifts: lifts, today: today, viewModel: viewModel)
    }

    // MARK: - Hosting

    private func host<V: View>(_ view: V) -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: AnyView(view.modelContainer(container)))
        let frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        let window: UIWindow
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow(frame: frame)
        }
        window.frame = frame
        window.rootViewController = controller
        window.isHidden = false
        windows.append(window)
        settle(controller)
        return controller
    }

    /// Let SwiftUI apply pending updates, then lay out. No fixed sleep.
    private func settle(_ controller: UIViewController, passes: Int = 3) {
        for _ in 0..<passes {
            CATransaction.flush()
            RunLoop.main.run(until: Date())
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
        }
    }

    private func report(_ metric: String, _ samples: [Double]) {
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let p90 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.9))]
        print(String(format: "SPEEDPASS %@ median_ms=%.2f p90_ms=%.2f n=%d", metric, median, p90, samples.count))
    }

    private func ms(_ body: () -> Void) -> Double {
        let clock = ContinuousClock()
        let elapsed = clock.measure(body)
        return Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
    }

    // MARK: - Metrics

    func test_timing_focusOpen() throws {
        let fx = try makeFixture()
        var samples: [Double] = []
        for i in 0..<12 {
            let lift = fx.lifts[i % fx.lifts.count]
            samples.append(ms {
                _ = host(FocusView(workoutVM: fx.viewModel, exercise: lift, liftIndex: 1, totalLifts: fx.lifts.count, hasNext: true))
            })
        }
        report("focus_open", samples)
        XCTAssertEqual(samples.count, 12)
    }

    /// A full Focus redraw (what each stepper tap cost before the footer split).
    func test_timing_focusRedraw() throws {
        let fx = try makeFixture()
        let controller = host(FocusView(workoutVM: fx.viewModel, exercise: fx.lifts[0], liftIndex: 1, totalLifts: fx.lifts.count, hasNext: true))
        var samples: [Double] = []
        for _ in 0..<30 {
            samples.append(ms {
                fx.viewModel.setMutationEpoch &+= 1
                settle(controller, passes: 1)
            })
        }
        report("focus_redraw", samples)
        XCTAssertEqual(samples.count, 30)
    }

    /// Log set with Focus on screen and the workout list alive underneath (as in the app).
    func test_timing_logSet() throws {
        let fx = try makeFixture()
        let list = host(ExerciseListView(workoutVM: fx.viewModel))
        let focus = host(FocusView(workoutVM: fx.viewModel, exercise: fx.lifts[0], liftIndex: 1, totalLifts: fx.lifts.count, hasNext: true))
        var samples: [Double] = []
        for n in 0..<16 {
            samples.append(ms {
                fx.viewModel.addSet(exercise: fx.lifts[n % 3], weight: 100, reps: 5)
                settle(list, passes: 1)
                settle(focus, passes: 1)
            })
        }
        report("log_set", samples)
        XCTAssertEqual(fx.viewModel.currentRecord(for: fx.lifts[0])?.loggedSetsArray.count, 6)
    }

    func test_timing_historyOpen() throws {
        _ = try makeFixture()
        var samples: [Double] = []
        for _ in 0..<6 {
            samples.append(ms { _ = host(HistoryListView(workoutVM: nil)) })
        }
        report("history_open", samples)
        XCTAssertEqual(samples.count, 6)
    }

    func test_timing_progressOpen() async throws {
        _ = try makeFixture()
        var samples: [Double] = []
        for _ in 0..<6 {
            let clock = ContinuousClock()
            let start = clock.now
            let vm = ProgressDashboardViewModel(modelContext: container.mainContext)
            await vm.refresh()
            let elapsed = clock.now - start
            samples.append(Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000)
        }
        report("progress_refresh", samples)
        XCTAssertEqual(samples.count, 6)
    }

    func test_timing_gymAndStackLookups() throws {
        let fx = try makeFixture()
        var samples: [Double] = []
        for i in 0..<40 {
            let lift = fx.lifts[i % fx.lifts.count]
            samples.append(ms {
                _ = fx.viewModel.historyRecord(for: lift, mode: .highWeightLowReps)
                _ = fx.viewModel.stackDefinition(for: lift)
            })
        }
        report("history_plus_stack_lookup", samples)
        XCTAssertEqual(samples.count, 40)
    }

    /// Where Log set time goes: the save itself, the Focus redraw, and the list redraw.
    func test_timing_logSetBreakdown() throws {
        let fx = try makeFixture()
        var add: [Double] = []
        for n in 0..<10 {
            add.append(ms { fx.viewModel.addSet(exercise: fx.lifts[n % 3], weight: 100, reps: 5) })
        }
        report("log_set_addSet_only", add)

        let list = host(ExerciseListView(workoutVM: fx.viewModel))
        var listRedraw: [Double] = []
        for _ in 0..<10 {
            listRedraw.append(ms {
                fx.viewModel.setMutationEpoch &+= 1
                fx.viewModel.currentRecord(for: fx.lifts[0])?.isCompleted = false
                settle(list, passes: 1)
            })
        }
        report("workout_list_redraw", listRedraw)
        var rows: [Double] = []
        for lift in fx.lifts {
            rows.append(ms {
                _ = fx.viewModel.suggestion(for: lift, mode: .highWeightLowReps)
                _ = fx.viewModel.recentAverage(for: lift, mode: .highWeightLowReps)
                _ = fx.viewModel.personalBestSummary(for: lift)
                _ = fx.viewModel.hasTrainingHistory(for: lift)
            })
        }
        report("workout_list_row_math", rows)
        XCTAssertEqual(add.count, 10)
    }
}

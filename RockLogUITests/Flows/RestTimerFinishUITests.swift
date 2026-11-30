//  Lee t365u (Nov 30 2026): "the timer continues after workout is finished".
//  Start a rest, finish while it is running, and check no rest pill, rest bar or
//  countdown is left, then again after a relaunch. Synthetic preset only.

import XCTest

final class RestTimerFinishUITests: RockLogUITestCase {

    func test_finishWhileResting_leavesNoRestTimer_evenAfterRelaunch() {
        launch(preset: "typical", extra: ["-RockLogRestTimer", "on", "-RockLogRelaunchStore"])
        selectPushIfNeeded()
        waitFor(UITestID.todayStart).tap()
        waitFor(UITestID.workoutExercise("UI Fresh Lift")).tap()
        waitForLogSet().tap()
        XCTAssertTrue(waitFor(UITestID.restSkip).isHittable, "the logged set started a rest")
        waitFor(UITestID.focusBack).tap()
        let bar = waitFor(UITestID.activeWorkoutBar)
        XCTAssertTrue(bar.label.hasPrefix("Rest"), "resting on the list: \(bar.label)")

        waitFor(UITestID.workoutFinish).tap()
        confirmFinishWorkout()
        waitFor(UITestID.effortSkip).tap()
        waitFor(UITestID.summaryDone).tap()
        assertNoRestTimer("after finish")

        app.terminate()
        launch(preset: "typical", extra: ["-RockLogRestTimer", "on", "-RockLogRelaunchStore", "-RockLogRelaunchKeep"])
        assertNoRestTimer("after relaunch")
    }

    private func assertNoRestTimer(_ tag: String) {
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 12) || element(UITestID.todayStart).exists,
                      "\(tag): app not back on the tabs")
        // Give a leftover countdown time to show itself.
        sleep(2)
        XCTAssertFalse(element(UITestID.restBar).exists, "\(tag): rest bar still shown")
        XCTAssertFalse(element(UITestID.restSkip).exists, "\(tag): rest Skip still shown")
        let bar = element(UITestID.activeWorkoutBar)
        if bar.exists {
            XCTAssertFalse(bar.label.hasPrefix("Rest"), "\(tag): rest countdown still running: \(bar.label)")
            XCTAssertFalse(bar.label.hasPrefix("Workout"), "\(tag): workout timer still running: \(bar.label)")
        }
    }
}

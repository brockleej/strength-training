//
//  FocusDeclutterUITests.swift
//  RockLogUITests
//
//  Nov 29 Focus declutter (Lee approved all eight): every moved control is
//  still reachable, and Log set stays on screen on every phone and text size.
//  Synthetic presets only.
//

import XCTest

final class FocusDeclutterUITests: RockLogUITestCase {

    private func openFresh(extra: [String] = []) {
        launch(preset: "typical", extra: extra)
        selectPushIfNeeded()
        waitFor(UITestID.todayStart).tap()
        waitFor(UITestID.workoutExercise("UI Fresh Lift")).tap()
        _ = waitForLogSet()
    }

    private func openMore() {
        let more = app.buttons["More options"]
        XCTAssertTrue(more.waitForExistence(timeout: 6))
        more.tap()
    }

    private func closeMenu() {
        // Tap the title area, away from the menu.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).tap()
    }

    /// 1. Prev / Next and "2 / 2" sit in the header.
    func test_header_holdsPositionAndPrevNext() {
        openFresh()
        let position = waitFor(UITestID.focusLiftPosition)
        XCTAssertTrue(position.label.hasPrefix("Lift "), position.label)
        XCTAssertLessThan(position.frame.minY, 140, "Position is in the header. frame=\(position.frame)")
        let previous = waitFor(UITestID.focusPrevious)
        XCTAssertTrue(previous.isHittable)
        XCTAssertLessThan(abs(previous.frame.midY - position.frame.midY), 12, "Previous is on the header line")
        previous.tap()
        XCTAssertTrue(waitFor(UITestID.focusLiftPosition).label.hasPrefix("Lift 1"), "Moved to the first lift")
    }

    /// 2. Load type is in •••; the footer no longer has the pill.
    func test_loadType_movedIntoMoreMenu() {
        openFresh()
        XCTAssertFalse(element(UITestID.focusLoadMode).exists, "No load-type pill in the footer")
        openMore()
        let load = waitFor(UITestID.focusLoadMode, timeout: 4)
        XCTAssertTrue(load.label.contains("Load type"), load.label)
        load.tap()
        let current = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Total'")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 4), "Load types listed")
        current.tap()   // picking the same type closes the menu and changes nothing
        XCTAssertTrue(waitForLogSet().isHittable)
        XCTAssertFalse(element(UITestID.focusLoadMode).exists, "Menu closed")
    }

    /// 3. Machine steps open from the Weight step hint, next to the +/− step.
    func test_weightStepHint_opensStepAndMachineSteps() {
        openFresh()
        let hint = waitFor(UITestID.stackOverride)
        XCTAssertTrue(hint.isHittable)
        XCTAssertTrue(hint.label.contains("Weight step"), hint.label)
        hint.tap()
        XCTAssertTrue(app.buttons["Every 15 lb"].waitForExistence(timeout: 4), "Machine steps in the hint menu")
        XCTAssertTrue(app.buttons["No machine steps"].exists)
        let cycle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '+/− by'")).firstMatch
        XCTAssertTrue(cycle.exists, "The +/− step change is in the same menu")
        cycle.tap()
        XCTAssertTrue(waitForLogSet().isHittable)
    }

    /// 4. Rest is a pill when idle; resting shows −15 / +15 / Skip. None of
    /// those turn auto-rest off for the lift.
    func test_restPill_expandsWhileResting_andChipsKeepAutoRestOn() {
        openFresh(extra: ["-RockLogRestTimer", "on"])
        let pill = waitFor(UITestID.restStart)
        XCTAssertTrue(pill.isHittable)
        XCTAssertFalse(element(UITestID.restBar).exists, "No countdown bar while idle")
        XCTAssertTrue(pill.label.contains("Auto-rest on"), pill.label)
        pill.tap()
        XCTAssertTrue(waitFor(UITestID.restBar).exists)
        XCTAssertFalse(element(UITestID.restStart).exists, "The pill becomes the bar")
        waitFor(UITestID.restPlus).tap()
        waitFor(UITestID.restMinus).tap()
        waitFor(UITestID.restSkip).tap()
        let back = waitFor(UITestID.restStart)
        XCTAssertTrue(back.label.contains("Auto-rest on"), "Skip and ±15 left auto-rest on: \(back.label)")
        XCTAssertTrue(waitForLogSet().isHittable)
    }

    /// 4b. Auto-rest on/off still reachable (hold the pill, or •••).
    func test_autoRestToggle_reachableFromPillAndMenu() {
        openFresh(extra: ["-RockLogRestTimer", "on"])
        let pill = waitFor(UITestID.restStart)
        pill.press(forDuration: 1.0)
        let off = app.buttons["Turn off auto-rest for this lift"]
        XCTAssertTrue(off.waitForExistence(timeout: 4), "Hold the pill for the on/off switch")
        off.tap()
        XCTAssertTrue(waitFor(UITestID.restStart).label.contains("Auto-rest off"))
        openMore()
        let menuRest = waitFor(UITestID.focusMenuRest, timeout: 4)
        XCTAssertTrue(menuRest.label.contains("off"), menuRest.label)
        menuRest.tap()
        XCTAssertTrue(waitFor(UITestID.restStart).label.contains("Auto-rest on"))
    }

    /// 5. Assist and Sides chips hide on a plain lift and live in •••.
    func test_assistAndSides_hiddenOnPlainLift_reachableFromMenu() {
        openFresh()
        XCTAssertFalse(element(UITestID.focusAssist).exists, "No Assist chip on a plain lift")
        XCTAssertFalse(element(UITestID.focusSides).exists, "No Sides chip on a plain lift")
        openMore()
        waitFor(UITestID.focusMenuAssist, timeout: 4).tap()
        XCTAssertTrue(waitFor(UITestID.focusAssist).exists, "Turned on: the chip appears to turn it off")
        XCTAssertTrue(element(UITestID.stepperIncrease("Assist")).exists, "Weight stepper reads Assist")
        element(UITestID.focusAssist).tap()
        openMore()
        waitFor(UITestID.focusMenuSides, timeout: 4).tap()
        XCTAssertTrue(waitFor(UITestID.focusSides).exists)
    }

    /// 6. Note: an icon by the name, then one muted line once saved.
    func test_note_iconByName_thenOneMutedLine() {
        openFresh()
        XCTAssertFalse(element(UITestID.focusNoteLine).exists, "No note line without a note")
        XCTAssertFalse(app.buttons["Add a note"].frame.height > 60, "No big note card")
        waitFor(UITestID.focusNoteButton).tap()
        let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.typeText("UI grip one finger wider")
        app.buttons["Save"].tap()
        let line = waitFor(UITestID.focusNoteLine)
        XCTAssertTrue(line.label.contains("UI grip one finger wider"), line.label)
        XCTAssertTrue(waitForLogSet().isHittable)
    }

    /// 7. Swipe hint shows on the first workouts (UI tests always start fresh).
    func test_swipeHint_showsOnAFreshInstall() {
        openFresh()
        waitForLogSet().tap()
        XCTAssertTrue(waitFor(UITestID.focusSet(1)).exists)
        XCTAssertTrue(element(UITestID.focusSwipeHint).waitForExistence(timeout: 4))
    }

    /// 8. Every footer control stays hittable at the largest text sizes,
    /// idle and while resting, on whichever phone runs the suite.
    func test_largestText_footerAndRestBarStayHittable() {
        openFresh(extra: ["-RockLogRestTimer", "on", "-RockLogDynamicType", "accessibility3"])
        for id in [UITestID.focusLogSet, UITestID.focusDone, UITestID.focusWarmup, UITestID.restStart, UITestID.stackOverride, UITestID.focusBack] {
            XCTAssertTrue(waitFor(id).isHittable, "\(id) idle. frame=\(element(id).frame)")
        }
        waitForLogSet().tap()
        XCTAssertTrue(waitFor(UITestID.restBar).exists)
        for id in [UITestID.focusLogSet, UITestID.restSkip, UITestID.restPlus, UITestID.restMinus, UITestID.focusDone] {
            XCTAssertTrue(waitFor(id).isHittable, "\(id) resting. frame=\(element(id).frame)")
        }
    }

    // MARK: - Screenshots (synthetic preset; attached to the result bundle)

    func test_zz_screenshots_focus() {
        launch(preset: "typical", extra: ["-RockLogRestTimer", "on"])
        selectPushIfNeeded()
        waitFor(UITestID.todayStart).tap()
        waitFor(UITestID.workoutExercise("UI Bench Press")).tap()
        _ = waitForLogSet()
        attach("focus-idle")
        waitForLogSet().tap()
        XCTAssertTrue(waitFor(UITestID.restBar).exists)
        attach("focus-resting")
        app.terminate()
        launch(preset: "typical", extra: ["-RockLogDynamicType", "accessibility3"])
        selectPushIfNeeded()
        waitFor(UITestID.todayStart).tap()
        waitFor(UITestID.workoutExercise("UI Bench Press")).tap()
        _ = waitForLogSet()
        attach("focus-largeText")
    }

    /// Regression: after set 1, set 2 opened at 0 lb x 10 (spare carry row).
    func test_setTwoPrefill_matchesSetOne_notZero() {
        launch(preset: "typical")
        selectPushIfNeeded()
        waitFor(UITestID.todayStart).tap()
        waitFor(UITestID.workoutExercise("UI Bench Press")).tap()
        let weight = waitFor(UITestID.stepperIncrease("Weight"))
        let reps = waitFor(UITestID.stepperIncrease("Reps"))
        let setOneWeight = Double((weight.value as? String) ?? "") ?? -1
        let setOneReps = (reps.value as? String) ?? ""
        XCTAssertGreaterThan(setOneWeight, 0, "Set 1 opens on last time's weight")
        waitForLogSet().tap()
        XCTAssertTrue(waitFor(UITestID.focusSet(1)).exists)
        let setTwoWeight = Double((weight.value as? String) ?? "") ?? -1
        XCTAssertEqual(setTwoWeight, setOneWeight, "Set 2 opens on set 1's weight, never 0")
        XCTAssertEqual((reps.value as? String) ?? "", setOneReps, "Set 2 opens on set 1's reps")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

//
//  FirstLaunchUITests.swift
//  RockLogUITests
//

import XCTest

final class FirstLaunchUITests: RockLogUITestCase {

    func test_firstLaunch_continueStaysDisabledUntilASplitIsPicked() {
        launch(preset: "empty")
        XCTAssertTrue(app.staticTexts["Pick a split or restore"].waitForExistence(timeout: 12))
        let continueButton = waitFor(UITestID.firstRunContinue)
        XCTAssertFalse(continueButton.isEnabled)

        element(UITestID.firstRunChoice("Push / Pull / Legs")).tap()
        XCTAssertTrue(continueButton.isEnabled)
    }

    func test_firstLaunch_leaveEmpty_showsEmptyHistoryAndNoSyntheticLifts() {
        launch(preset: "empty")
        element(UITestID.firstRunChoice("Push / Pull / Legs")).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunLeaveEmpty).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunSkip).tap()

        tapTab("History")
        XCTAssertTrue(element(UITestID.historyEmpty).waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["No workouts yet"].exists)

        tapTab("Workout")
        let push = element(UITestID.todayDay("Push"))
        if push.waitForExistence(timeout: 4) { push.tap() }
        waitFor(UITestID.todayStart).tap()
        XCTAssertTrue(app.staticTexts["Add exercise"].waitForExistence(timeout: 8))
        XCTAssertFalse(element(UITestID.workoutExercise("UI Bench Press")).exists)
    }

    func test_firstLaunch_starters_pinACatalogBench() {
        launch(preset: "empty")
        element(UITestID.firstRunChoice("Push / Pull / Legs")).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunStarters).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunSkip).tap()

        tapTab("Workout")
        let push = element(UITestID.todayDay("Push"))
        if push.waitForExistence(timeout: 4) { push.tap() }
        waitFor(UITestID.todayStart).tap()
        XCTAssertTrue(
            element(UITestID.workoutExercise("Dumbbell Bench Press")).waitForExistence(timeout: 8)
        )
    }

    func test_firstLaunch_showsApprovedBestForCopyAndDeskReset() {
        launch(
            preset: "empty",
            environment: ["ROCKLOG_SCREENSHOT_DIR": screenshotDir]
        )
        XCTAssertTrue(app.staticTexts["Pick a split or restore"].waitForExistence(timeout: 12))
        saveShot("first-run-presets-top")

        assertCopy(SplitPresetCopy.broSplit)
        assertCopy(SplitPresetCopy.pushPullLegs)
        assertCopy(SplitPresetCopy.pplPosterior)
        assertCopy(SplitPresetCopy.upperLower)

        revealDeskReset()
        assertCopy(SplitPresetCopy.deskReset)
        saveShot("first-run-presets-desk-reset")
    }

    func test_firstLaunch_deskReset_startersPinDeskLifts() {
        finishDeskResetSetup()

        tapTab("Workout")
        let upper = element(UITestID.todayDay("Upper"))
        if upper.waitForExistence(timeout: 4) { upper.tap() }
        waitFor(UITestID.todayStart).tap()
        XCTAssertTrue(element(UITestID.workoutExercise("Face Pull")).waitForExistence(timeout: 8))
        XCTAssertTrue(element(UITestID.workoutExercise("Dumbbell Bench Press")).exists)
        XCTAssertFalse(element(UITestID.workoutExercise("Dumbbell Curl")).exists)
        saveShot("desk-reset-upper-starters")
    }

    func test_firstLaunch_deskReset_fullBodyStarters() {
        finishDeskResetSetup()

        tapTab("Workout")
        let fullBody = element(UITestID.todayDay("Full Body"))
        if fullBody.waitForExistence(timeout: 4) { fullBody.tap() }
        waitFor(UITestID.todayStart).tap()
        XCTAssertTrue(element(UITestID.workoutExercise("Hip Thrust")).waitForExistence(timeout: 8))
        XCTAssertTrue(element(UITestID.workoutExercise("Back Extension")).exists)
        XCTAssertFalse(element(UITestID.workoutExercise("Goblet Squat")).exists)
        saveShot("desk-reset-full-body-starters")
    }

    private func finishDeskResetSetup() {
        launch(preset: "empty")
        revealDeskReset()
        element(UITestID.firstRunChoice("Desk Reset")).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunStarters).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunSkip).tap()
    }

    private var screenshotDir: String {
        ProcessInfo.processInfo.environment["ROCKLOG_SCREENSHOT_DIR"]
            ?? "\(NSHomeDirectory())/rocklog-pan-fix/runs/20261130-presets/screenshots"
    }

    private func revealDeskReset() {
        let desk = element(UITestID.firstRunChoice("Desk Reset"))
        for _ in 0..<6 {
            if desk.exists, desk.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(desk.waitForExistence(timeout: 4), "Desk Reset was not on the first-run list")
    }

    private func assertCopy(_ copy: SplitPresetCopy) {
        let card = element(UITestID.firstRunChoice(copy.title))
        if !card.exists || !card.isHittable {
            for _ in 0..<6 {
                if card.exists, card.isHittable { break }
                app.swipeUp()
            }
        }
        XCTAssertTrue(card.waitForExistence(timeout: 4), "Missing preset \(copy.title)")
        XCTAssertTrue(app.staticTexts[copy.bestFor].exists, "Missing \(copy.bestFor)")
        XCTAssertTrue(app.staticTexts[copy.summary].exists, "Missing \(copy.summary)")
    }

    private func saveShot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let dir = URL(fileURLWithPath: screenshotDir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(name).png")
        try? app.screenshot().pngRepresentation.write(to: url)
    }
}

private struct SplitPresetCopy {
    let title: String
    let bestFor: String
    let summary: String

    static let broSplit = SplitPresetCopy(
        title: "Bro Split",
        bestFor: "Best for gym regulars who want bigger arms",
        summary: "Simple 3-day rotation with extra arm work"
    )
    static let pushPullLegs = SplitPresetCopy(
        title: "Push / Pull / Legs",
        bestFor: "Best for building muscle all over",
        summary: "Balanced growth, flexible 3\u{2013}6 days a week"
    )
    static let pplPosterior = SplitPresetCopy(
        title: "PPL + Posterior",
        bestFor: "Best for athletes and runners",
        summary: "Extra glute and hamstring power"
    )
    static let upperLower = SplitPresetCopy(
        title: "Upper / Lower",
        bestFor: "Best for beginners and busy schedules",
        summary: "Hits everything twice a week"
    )
    static let deskReset = SplitPresetCopy(
        title: "Desk Reset",
        bestFor: "Best for office workers",
        summary: "Balanced strength with extra back, glute and hip work"
    )

}

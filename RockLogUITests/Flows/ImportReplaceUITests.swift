//
//  ImportReplaceUITests.swift
//  RockLogUITests
//
//  Opening a planned-workout file: ONE alert with Replace my next N workouts,
//  Add to the end of my plan, and Cancel. Synthetic files only.
//  planWaiting seeds two waiting workouts: Push (A week) then Pull (B week).
//

import XCTest

final class ImportReplaceUITests: RockLogUITestCase {

    private let hotelA = "UI Hotel A"
    private let hotelB = "UI Hotel B"
    private let hotelC = "UI Hotel C"

    // MARK: - One workout in the file

    func test_oneDayFile_replace_swapsOnlyTheNextWorkout() {
        openFile(days: [hotelA])
        let alert = waitForImportAlert(title: "Add 1 workout from this file?")
        XCTAssertTrue(alert.staticTexts["This will replace your next workout: Push A. Everything after it stays in order."].exists)
        attachScreenshot(named: "import-alert-1-workout")
        XCTAssertTrue(alert.buttons["Replace my next workout (Push A)"].exists)
        XCTAssertTrue(alert.buttons["Add to the end of my plan"].exists)
        XCTAssertTrue(alert.buttons["Cancel"].exists)

        tapImport("Replace my next workout (Push A)")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow(hotelA)).waitForExistence(timeout: 8))
        XCTAssertTrue(element(UITestID.plannedRow("Pull")).exists)
        XCTAssertFalse(element(UITestID.plannedRow("Push")).exists, "Push was the next workout, so it is replaced")
        assertRowOrder([hotelA, "Pull"])
    }

    func test_oneDayFile_add_appendsAfterTheWaitingWorkouts() {
        openFile(days: [hotelA])
        _ = waitForImportAlert(title: "Add 1 workout from this file?")

        tapImport("Add to the end of my plan")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow(hotelA)).waitForExistence(timeout: 8))
        assertRowOrder(["Push", "Pull", hotelA])
    }

    func test_oneDayFile_cancel_changesNothing() {
        openFile(days: [hotelA])
        _ = waitForImportAlert(title: "Add 1 workout from this file?")

        tapImport("Cancel")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow("Push")).waitForExistence(timeout: 8))
        XCTAssertTrue(element(UITestID.plannedRow("Pull")).exists)
        XCTAssertFalse(element(UITestID.plannedRow(hotelA)).exists)
    }

    // MARK: - Three workouts in the file (more than the two waiting)

    func test_threeDayFile_replace_usesWhatIsLeft_andAddsAllThree() {
        openFile(days: [hotelA, hotelB, hotelC])
        let alert = waitForImportAlert(title: "Add 3 workouts from this file?")
        XCTAssertTrue(alert.staticTexts[
            "Your plan only has 2 workouts left. This will replace them: Push A, Pull B. Finished workouts in History are never changed."
        ].exists)
        attachScreenshot(named: "import-alert-3-workouts")
        XCTAssertTrue(alert.buttons["Replace my next 3 workouts"].exists)

        tapImport("Replace my next 3 workouts")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow(hotelA)).waitForExistence(timeout: 8))
        XCTAssertTrue(element(UITestID.plannedRow(hotelC)).exists)
        XCTAssertFalse(element(UITestID.plannedRow("Push")).exists)
        XCTAssertFalse(element(UITestID.plannedRow("Pull")).exists)
        assertRowOrder([hotelA, hotelB, hotelC])
    }

    func test_threeDayFile_add_appendsAsOneBlock() {
        openFile(days: [hotelA, hotelB, hotelC])
        _ = waitForImportAlert(title: "Add 3 workouts from this file?")

        tapImport("Add to the end of my plan")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow(hotelA)).waitForExistence(timeout: 8))
        assertRowOrder(["Push", "Pull", hotelA, hotelB, hotelC])
    }

    func test_threeDayFile_cancel_changesNothing() {
        openFile(days: [hotelA, hotelB, hotelC])
        _ = waitForImportAlert(title: "Add 3 workouts from this file?")

        tapImport("Cancel")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow("Push")).waitForExistence(timeout: 8))
        XCTAssertFalse(element(UITestID.plannedRow(hotelA)).exists)
    }

    // MARK: - Nothing waiting: the alert names the next split days

    func test_threeDayFile_noWaitingPlan_namesTheNextThreeSplitDays() {
        openFile(days: [hotelA, hotelB, hotelC], preset: "typical")
        let alert = waitForImportAlert(title: "Add 3 workouts from this file?")
        XCTAssertTrue(alert.staticTexts[
            "This will replace your next 3 workouts: Push, Pull, Legs. Everything after them stays in order."
        ].exists)

        tapImport("Replace my next 3 workouts")

        assertNoSecondAlert()
        XCTAssertTrue(element(UITestID.plannedRow(hotelA)).waitForExistence(timeout: 8))
        assertRowOrder([hotelA, hotelB, hotelC])
    }

    // MARK: - Helpers

    private func openFile(days: [String], preset: String = "planWaiting") {
        launch(
            preset: preset,
            environment: SyntheticPayloads.environment(json: SyntheticPayloads.programHotel(days: days))
        )
    }

    @discardableResult
    private func waitForImportAlert(title: String) -> XCUIElement {
        let alert = app.alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: 12), "Missing import alert \(title)")
        return alert
    }

    /// System alert buttons expose their title as the only handle. The
    /// `import.*` identifiers on them do not reach XCUITest (checked on iOS 27.0).
    private func tapImport(_ label: String) {
        let button = app.alerts.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: 6), "Missing alert button \(label)")
        button.tap()
    }

    /// The old second question and the result alert must not come back.
    private func assertNoSecondAlert() {
        XCTAssertFalse(app.alerts["Also change your weekly days?"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.alerts.firstMatch.exists, "A second alert appeared: \(app.alerts.firstMatch.label)")
    }

    private func assertRowOrder(_ days: [String], file: StaticString = #filePath, line: UInt = #line) {
        var last: CGFloat = -1
        for day in days {
            let row = element(UITestID.plannedRow(day))
            XCTAssertTrue(row.waitForExistence(timeout: 6), "Missing row \(day)", file: file, line: line)
            XCTAssertGreaterThan(row.frame.minY, last, "\(day) is out of order", file: file, line: line)
            last = row.frame.minY
        }
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

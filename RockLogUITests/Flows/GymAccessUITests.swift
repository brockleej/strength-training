//
//  GymAccessUITests.swift
//  RockLogUITests
//
//  Add one synthetic gym in Settings, then tap the existing Today button.
//

import XCTest

final class GymAccessUITests: RockLogUITestCase {
    func test_addGymInSettings_thenTodayButtonShowsTheCode() {
        launch(preset: "typical")
        tapTab("Settings")
        scrollUntilHittable(element(UITestID.settingsGyms))
        element(UITestID.settingsGyms).tap()
        scrollUntilHittable(element(UITestID.settingsGymAccess))
        element(UITestID.settingsGymAccess).tap()
        let add = element(UITestID.gymAccessAdd)
        scrollUntilHittable(add)
        add.tap()
        let name = waitFor(UITestID.gymAccessName)
        name.tap()
        name.typeText("UI Gym")
        let code = waitFor(UITestID.gymAccessBarcode)
        code.tap()
        code.typeText("12345")
        waitFor(UITestID.gymAccessSave).tap()
        XCTAssertTrue(element(UITestID.gymAccessRow("UI Gym")).waitForExistence(timeout: 4))
        // Isolated defaults: only the gym this test just added, no leftovers.
        let gymRows = app.descendants(matching: .any)
            .matching(identifier: UITestID.gymAccessRow("UI Gym"))
        XCTAssertEqual(gymRows.count, 1, "Expected exactly one UI Gym row; storage is leaking between launches")

        tapTab("Workout")
        waitFor(UITestID.todayGymPass).tap()
        let shown = waitFor(UITestID.gymPassCode)
        XCTAssertTrue(shown.label.contains("12345"))
        waitFor(UITestID.gymPassClose).tap()
    }

    /// 1.2.3 report: Save looked dead with a code typed and the name scrolled away.
    func test_newBarcodeGym_saveWaitsForName_andSaysSo() {
        launch(preset: "typical")
        tapTab("Settings")
        scrollUntilHittable(element(UITestID.settingsGyms))
        element(UITestID.settingsGyms).tap()
        scrollUntilHittable(element(UITestID.settingsGymAccess))
        element(UITestID.settingsGymAccess).tap()
        let add = element(UITestID.gymAccessAdd)
        scrollUntilHittable(add)
        add.tap()
        let code = waitFor(UITestID.gymAccessBarcode)
        code.tap()
        code.typeText("Z98 765\n")
        let save = waitFor(UITestID.gymAccessSave)
        XCTAssertFalse(save.isEnabled, "Save needs a name")
        // Typing the code scrolls the form; on SE the Name row leaves the
        // screen (what Lee saw). The hint row says why and jumps back to Name.
        let hint = waitFor(UITestID.gymAccessNameHint)
        scrollUntilHittable(hint)
        hint.tap()
        let name = element(UITestID.gymAccessName)
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertTrue(name.waitForHasFocus(timeout: 4), "Tapping the hint should put the cursor in Name")
        name.typeText("Hint Gym")
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(element(UITestID.gymAccessNameHint).exists)
        save.tap()
        XCTAssertTrue(element(UITestID.gymAccessRow("Hint Gym")).waitForExistence(timeout: 4))
    }
}

private extension XCUIElement {
    func waitForHasFocus(timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}

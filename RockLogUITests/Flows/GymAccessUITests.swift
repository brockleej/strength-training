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
        code.typeText("Z98 765")
        let save = waitFor(UITestID.gymAccessSave)
        XCTAssertFalse(save.isEnabled, "Save needs a name")
        XCTAssertTrue(element(UITestID.gymAccessNameHint).waitForExistence(timeout: 4), "Hint explains the grey Save")
        // Typing the code scrolls the form; on SE the name row leaves the screen
        // (that is what Lee saw). Scroll back up without dismissing the sheet.
        let name = element(UITestID.gymAccessName)
        for _ in 0..<4 where !(name.exists && name.isHittable && name.frame.minY > save.frame.maxY) {
            code.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(save.exists, "The sheet should still be open")
        name.tap()
        if (name.value(forKey: "hasKeyboardFocus") as? Bool) != true { name.tap() }
        name.typeText("Hint Gym")
        XCTAssertTrue(save.isEnabled)
        XCTAssertFalse(element(UITestID.gymAccessNameHint).exists)
        save.tap()
        XCTAssertTrue(element(UITestID.gymAccessRow("Hint Gym")).waitForExistence(timeout: 4))
    }
}

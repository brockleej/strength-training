//  Programs → Export planned workouts opens the share sheet with the
//  .rocklogprogram file (Lee t362u, Nov 30 2026). Synthetic plan preset only.

import XCTest

final class ProgramExportUITests: RockLogUITestCase {

    func test_programsExport_opensShareSheetWithThePlanFile() {
        launch(preset: "planWaiting")
        waitFor(UITestID.workoutPrograms).tap()
        waitFor(UITestID.settingsEditSplit)
        // The List builds rows lazily: on iPhone SE the button exists only once scrolled to.
        let export = element(UITestID.programsExport)
        scrollUntilHittable(export)
        XCTAssertTrue(export.label.contains("Export planned workouts"), "label=\(export.label)")
        keepScreenshot("Programs Export button")
        export.tap()

        let sheet = app.otherElements["ActivityListView"]
        let fileTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'RockLog plan'")).firstMatch
        let shareAction = app.buttons.matching(NSPredicate(format: "label IN {'Save to Files', 'Copy', 'AirDrop'}")).firstMatch
        let shown = [sheet, fileTitle, shareAction].contains { $0.waitForExistence(timeout: 8) }
        keepScreenshot("Export share sheet")
        XCTAssertTrue(shown, "The share sheet did not open with the plan file")
        XCTAssertFalse(app.alerts["Error"].exists, "Export showed an error instead of the share sheet")
    }

    private func keepScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

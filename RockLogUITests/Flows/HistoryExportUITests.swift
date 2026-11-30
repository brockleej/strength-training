//  History → Export: All history and New since last export open the share
//  sheet with the RockCoach file (Lee t365u, Nov 30 2026). Synthetic presets only.

import XCTest

final class HistoryExportUITests: RockLogUITestCase {

    func test_historyExport_allHistory_opensShareSheet() {
        exportAndExpectShareSheet(identifier: UITestID.historyExportAll, label: "All history", shot: "History export menu")
    }

    func test_historyExport_newSinceLastExport_opensShareSheet() {
        exportAndExpectShareSheet(identifier: UITestID.historyExportNew, label: "New since last export", shot: nil)
    }

    func test_historyExport_withNoHistory_saysSo() {
        launch(preset: "empty")
        element(UITestID.firstRunChoice("Push / Pull / Legs")).tap()   // same first run as FirstLaunchUITests
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunLeaveEmpty).tap()
        waitFor(UITestID.firstRunContinue).tap()
        waitFor(UITestID.firstRunSkip).tap()
        tapTab("History")
        waitFor(UITestID.historyExport).tap()
        tapMenuItem(identifier: UITestID.historyExportNew, label: "New since last export")
        let alert = app.alerts["Export"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No message when there is nothing to export")
        XCTAssertTrue(alert.staticTexts["No finished workouts to export yet."].exists)
        alert.buttons["OK"].tap()
    }

    private func exportAndExpectShareSheet(identifier: String, label: String, shot: String?) {
        launch(preset: "typical")
        tapTab("History")
        let export = waitFor(UITestID.historyExport)
        XCTAssertEqual(export.label, "Export history")
        export.tap()
        if let shot { keepScreenshot(shot) }
        tapMenuItem(identifier: identifier, label: label)

        let sheet = app.otherElements["ActivityListView"]
        let fileTitle = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'sessions'")).firstMatch
        let shareAction = app.buttons.matching(NSPredicate(format: "label IN {'Save to Files', 'Copy', 'AirDrop'}")).firstMatch
        let shown = [sheet, fileTitle, shareAction].contains { $0.waitForExistence(timeout: 8) }
        keepScreenshot("Share sheet: \(label)")
        XCTAssertTrue(shown, "The share sheet did not open for \(label)")
        XCTAssertFalse(app.alerts["Export"].exists, "\(label) showed a message instead of the share sheet")
    }

    private func keepScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

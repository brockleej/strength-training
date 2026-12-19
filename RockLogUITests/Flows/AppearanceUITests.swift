//
//  AppearanceUITests.swift
//  RockLogUITests
//
//  Settings → Appearance. Synthetic typical preset only.
//

import XCTest

final class AppearanceUITests: RockLogUITestCase {

    private let names = ["orange", "denim", "pale", "green", "reddish"]

    func test_settingsSwitchesAllFiveThemesAndIcons() {
        launch(preset: "typical")
        openAppearance()

        assertSelected(UITestID.settingsTheme("orange"))
        let orangeIcon = element(UITestID.settingsIcon("orange"))
        scrollUntilHittable(orangeIcon)
        assertSelected(UITestID.settingsIcon("orange"))

        for name in names {
            scrollToTop(showing: element(UITestID.settingsTheme("orange")))
            let theme = element(UITestID.settingsTheme(name))
            scrollUntilHittable(theme)
            theme.tap()
            assertSelected(UITestID.settingsTheme(name))

            let icon = element(UITestID.settingsIcon(name))
            scrollUntilHittable(icon)
            icon.tap()
            assertSelected(UITestID.settingsIcon(name))
        }
    }

    func test_themeAndIconPersistAcrossRelaunch() {
        launch(preset: "typical", extra: ["-RockLogRelaunchStore"])
        openAppearance()
        let theme = element(UITestID.settingsTheme("green"))
        scrollUntilHittable(theme)
        theme.tap()
        assertSelected(UITestID.settingsTheme("green"))
        let icon = element(UITestID.settingsIcon("reddish"))
        scrollUntilHittable(icon)
        icon.tap()
        assertSelected(UITestID.settingsIcon("reddish"))
        assertSummary("green reddish")

        app.terminate()
        launch(
            preset: "typical",
            extra: ["-RockLogRelaunchStore", "-RockLogRelaunchKeep"]
        )
        openAppearance()
        assertSummary("green reddish")
        let savedTheme = element(UITestID.settingsTheme("green"))
        scrollUntilHittable(savedTheme)
        assertSelected(UITestID.settingsTheme("green"))
        let savedIcon = element(UITestID.settingsIcon("reddish"))
        scrollUntilHittable(savedIcon)
        assertSelected(UITestID.settingsIcon("reddish"))
    }

    private func assertSummary(_ value: String) {
        let summary = element(UITestID.settingsAppearanceSummary)
        if !summary.exists || !summary.isHittable {
            scrollToTop(showing: summary)
        }
        XCTAssertTrue(summary.waitForExistence(timeout: 8), "Missing appearance summary")
        let showsSavedChoice = NSPredicate(format: "value == %@", value)
        let expectation = XCTNSPredicateExpectation(predicate: showsSavedChoice, object: summary)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 6), .completed, value)
    }

    private func assertSelected(_ identifier: String) {
        let row = element(identifier)
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Missing \(identifier)")
        let selected = NSPredicate(format: "value == 'selected'")
        let expectation = XCTNSPredicateExpectation(predicate: selected, object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 6), .completed, identifier)
    }

    private func openAppearance() {
        tapTab("Settings")
        let link = element(UITestID.settingsAppearance)
        scrollUntilHittable(link)
        link.tap()
        XCTAssertTrue(element(UITestID.settingsTheme("orange")).waitForExistence(timeout: 8))
    }
}

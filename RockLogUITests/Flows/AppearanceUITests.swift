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
        let icon = element(UITestID.settingsIcon("reddish"))
        scrollUntilHittable(icon)
        icon.tap()
        assertSelected(UITestID.settingsTheme("green"))
        assertSelected(UITestID.settingsIcon("reddish"))

        app.terminate()
        launch(
            preset: "typical",
            extra: ["-RockLogRelaunchStore", "-RockLogRelaunchKeep"]
        )
        openAppearance()
        let savedTheme = element(UITestID.settingsTheme("green"))
        scrollUntilHittable(savedTheme)
        assertSelected(UITestID.settingsTheme("green"))
        let savedIcon = element(UITestID.settingsIcon("reddish"))
        scrollUntilHittable(savedIcon)
        assertSelected(UITestID.settingsIcon("reddish"))
        scrollToTop(showing: element(UITestID.settingsTheme("orange")))
        XCTAssertEqual(element(UITestID.settingsTheme("orange")).value as? String, "unselected")
    }

    private func assertSelected(_ identifier: String) {
        let row = element(identifier)
        XCTAssertEqual(row.value as? String, "selected", identifier)
        XCTAssertTrue(row.isSelected, identifier)
    }

    private func openAppearance() {
        tapTab("Settings")
        let link = element(UITestID.settingsAppearance)
        scrollUntilHittable(link)
        link.tap()
        XCTAssertTrue(element(UITestID.settingsTheme("orange")).waitForExistence(timeout: 8))
    }
}

//
//  AppAppearanceTests.swift
//  RockLogTests
//
//  Theme and icon choices: names, accent colors, and UserDefaults persistence.
//  Synthetic only. No workout history.
//

import XCTest
import SwiftUI
import UIKit
@testable import RockLog

@MainActor
final class AppAppearanceTests: XCTestCase {

    private func components(of color: Color) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }

    private func assertHex(_ hex: UInt32, matches color: Color, file: StaticString = #filePath, line: UInt = #line) {
        let c = components(of: color)
        XCTAssertEqual(c.r, CGFloat((hex >> 16) & 0xFF) / 255, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.g, CGFloat((hex >> 8) & 0xFF) / 255, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.b, CGFloat(hex & 0xFF) / 255, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(c.a, 1, accuracy: 0.001, file: file, line: line)
    }

    func test_fiveThemes_andOrangeIsTheDefault() {
        XCTAssertEqual(AppColorTheme.allCases.map(\.rawValue), ["orange", "denim", "pale", "green", "reddish"])
        XCTAssertEqual(AppColorTheme.default, .orange)
        XCTAssertEqual(AppColorTheme.orange.detail, "Orange on slate")
        XCTAssertEqual(AppColorTheme.denim.detail, "Denim on slate")
        XCTAssertEqual(AppColorTheme.pale.detail, "Pale blue-grey on slate")
        XCTAssertEqual(AppColorTheme.green.detail, "Green on slate")
        XCTAssertEqual(AppColorTheme.reddish.detail, "Reddish on slate")
    }

    func test_brightIceBlue_isNotATheme() {
        XCTAssertNil(AppColorTheme(rawValue: "ice"))
        XCTAssertEqual(AppColorTheme.resolved("ice"), .orange)
        XCTAssertEqual(AppColorTheme.resolved(nil), .orange)
        XCTAssertEqual(AppColorTheme.resolved(""), .orange)
        XCTAssertEqual(AppColorTheme.resolved("5AB8F5"), .orange)
        for theme in AppColorTheme.allCases {
            XCTAssertNotEqual(theme.accentHex, 0x5AB8F5, theme.rawValue)
        }
    }

    func test_accentHexesMatchTheApprovedArtwork() {
        XCTAssertEqual(AppColorTheme.orange.accentHex, 0xE88628)
        XCTAssertEqual(AppColorTheme.denim.accentHex, 0x3D6DA4)
        XCTAssertEqual(AppColorTheme.pale.accentHex, 0xA7B2BB)
        XCTAssertEqual(AppColorTheme.green.accentHex, 0x637D57)
        XCTAssertEqual(AppColorTheme.reddish.accentHex, 0xA7473B)
        let hexes = Set(AppColorTheme.allCases.map(\.accentHex))
        XCTAssertEqual(hexes.count, 5)
    }

    func test_onAccent_isDarkOnLightAccents_andWhiteOnDenimAndReddish() {
        XCTAssertEqual(AppColorTheme.orange.onAccentHex, 0x14181E)
        XCTAssertEqual(AppColorTheme.pale.onAccentHex, 0x14181E)
        XCTAssertEqual(AppColorTheme.green.onAccentHex, 0x14181E)
        XCTAssertEqual(AppColorTheme.denim.onAccentHex, 0xFFFFFF)
        XCTAssertEqual(AppColorTheme.reddish.onAccentHex, 0xFFFFFF)
    }

    func test_accentDeep_isDarkerThanTheAccent() {
        for theme in AppColorTheme.allCases {
            let accent = theme.accentHex
            let deep = theme.accentDeepHex
            XCTAssertLessThanOrEqual((deep >> 16) & 0xFF, (accent >> 16) & 0xFF, theme.rawValue)
            XCTAssertLessThanOrEqual((deep >> 8) & 0xFF, (accent >> 8) & 0xFF, theme.rawValue)
            XCTAssertLessThanOrEqual(deep & 0xFF, accent & 0xFF, theme.rawValue)
            XCTAssertNotEqual(deep, accent, theme.rawValue)
        }
    }

    func test_paletteDrivesUpliftAccent() {
        let previous = UpliftPalette.theme
        defer { UpliftPalette.theme = previous }
        for theme in AppColorTheme.allCases {
            UpliftPalette.theme = theme
            assertHex(theme.accentHex, matches: Color.uplift.accent)
            assertHex(theme.accentHex, matches: Color.uplift.weightTint)
            assertHex(theme.onAccentHex, matches: Color.uplift.onAccent)
            assertHex(theme.accentDeepHex, matches: Color.uplift.accentDeep)
            let soft = components(of: Color.uplift.accentSoft)
            XCTAssertEqual(soft.a, 0.16, accuracy: 0.001, theme.rawValue)
        }
    }

    func test_iconNames_mapOrangeToPrimary_andTheOtherFourToAssetNames() {
        XCTAssertEqual(AppIconChoice.allCases.map(\.rawValue), AppColorTheme.allCases.map(\.rawValue))
        XCTAssertEqual(AppIconChoice.default, .orange)
        XCTAssertNil(AppIconChoice.orange.alternateIconName)
        XCTAssertEqual(AppIconChoice.denim.alternateIconName, "AppIconDenim")
        XCTAssertEqual(AppIconChoice.pale.alternateIconName, "AppIconPale")
        XCTAssertEqual(AppIconChoice.green.alternateIconName, "AppIconGreen")
        XCTAssertEqual(AppIconChoice.reddish.alternateIconName, "AppIconReddish")
        let names = Set(AppIconChoice.allCases.compactMap(\.alternateIconName))
        XCTAssertEqual(names.count, 4)

        for choice in AppIconChoice.allCases {
            XCTAssertEqual(AppIconChoice.matching(alternateIconName: choice.alternateIconName), choice)
        }
        XCTAssertEqual(AppIconChoice.matching(alternateIconName: nil), .orange)
        XCTAssertEqual(AppIconChoice.matching(alternateIconName: ""), .orange)
        XCTAssertEqual(AppIconChoice.matching(alternateIconName: "   "), .orange)
        XCTAssertEqual(AppIconChoice.matching(alternateIconName: "AppIconIce"), .orange)
        XCTAssertNil(AppIconChoice(rawValue: "ice"))
        XCTAssertEqual(AppIconChoice.resolved("nope"), .orange)
    }

    func test_themeAndIcon_persistInUserDefaults() {
        let name = "RockLogAppearance-\(UUID().uuidString)"
        let first = UserDefaults(suiteName: name)!
        defer { first.removePersistentDomain(forName: name) }

        XCTAssertEqual(AppearancePreferences.theme(in: first), .orange)
        XCTAssertEqual(AppearancePreferences.icon(in: first), .orange)

        for theme in AppColorTheme.allCases {
            AppearancePreferences.setTheme(theme, in: first)
            let again = UserDefaults(suiteName: name)!
            XCTAssertEqual(AppearancePreferences.theme(in: again), theme)
        }
        for icon in AppIconChoice.allCases {
            AppearancePreferences.setIcon(icon, in: first)
            let again = UserDefaults(suiteName: name)!
            XCTAssertEqual(AppearancePreferences.icon(in: again), icon)
        }

        AppearancePreferences.setTheme(.green, in: first)
        AppearancePreferences.setIcon(.reddish, in: first)
        XCTAssertEqual(AppearancePreferences.theme(in: first), .green)
        XCTAssertEqual(AppearancePreferences.icon(in: first), .reddish)
        XCTAssertNil(first.string(forKey: "ice"))
    }

    func test_relaunchSuite_keepsTheme_andAFreshRelaunchClearsIt() {
        let wipe = AppDefaults.make(arguments: [
            "RockLog",
            UITestLaunch.testingArgument,
            UITestLaunch.relaunchStoreArgument,
        ])
        defer { AppDefaults.tearDown(wipe) }
        XCTAssertEqual(wipe.suiteName, AppDefaults.relaunchSuiteName)
        AppearancePreferences.setTheme(.pale, in: wipe.local)
        AppearancePreferences.setIcon(.green, in: wipe.local)

        let kept = AppDefaults.make(arguments: [
            "RockLog",
            UITestLaunch.testingArgument,
            UITestLaunch.relaunchStoreArgument,
            UITestLaunch.relaunchKeepArgument,
        ])
        XCTAssertEqual(AppearancePreferences.theme(in: kept.local), .pale)
        XCTAssertEqual(AppearancePreferences.icon(in: kept.local), .green)

        let fresh = AppDefaults.make(arguments: [
            "RockLog",
            UITestLaunch.testingArgument,
            UITestLaunch.relaunchStoreArgument,
        ])
        XCTAssertEqual(AppearancePreferences.theme(in: fresh.local), .orange)
        XCTAssertEqual(AppearancePreferences.icon(in: fresh.local), .orange)
        AppDefaults.tearDown(fresh)
    }
}

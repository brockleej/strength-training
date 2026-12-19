//  Live accent for RockLog. Views read `Color.uplift.accent`, which follows
//  `UpliftPalette`. The choice is phone-only UserDefaults (not a backup field).

import SwiftUI
import UIKit

enum UpliftPalette {
    static var theme: AppColorTheme = .orange
}

@MainActor
@Observable
final class AppAppearanceStore {
    static let shared = AppAppearanceStore()

    private(set) var theme: AppColorTheme
    private(set) var icon: AppIconChoice
    var iconError: String?

    private init() {
        let defaults = AppDefaults.local
        var theme = AppearancePreferences.theme(in: defaults)
        var icon = AppearancePreferences.icon(in: defaults)
        #if DEBUG
        if let saved = AppearanceRelaunchMirror.readIfKeeping() {
            theme = saved.theme
            icon = saved.icon
            AppearancePreferences.setTheme(theme, in: defaults)
            AppearancePreferences.setIcon(icon, in: defaults)
        }
        #endif
        self.theme = theme
        self.icon = icon
        UpliftPalette.theme = theme
    }

    static func bootstrap() {
        _ = shared
    }

    func select(theme: AppColorTheme) {
        UpliftPalette.theme = theme
        AppearancePreferences.setTheme(theme, in: AppDefaults.local)
        self.theme = theme
        mirrorForRelaunch()
    }

    func select(icon: AppIconChoice) {
        AppearancePreferences.setIcon(icon, in: AppDefaults.local)
        self.icon = icon
        mirrorForRelaunch()
        Task { await apply(icon) }
    }

    private func mirrorForRelaunch() {
        #if DEBUG
        AppearanceRelaunchMirror.save(theme: theme, icon: icon)
        #endif
    }

    func applyStoredIcon() async {
        await apply(icon)
    }

    private func apply(_ choice: AppIconChoice) async {
        guard !UITestLaunch.isEnabled, !RockLogTestHost.isUnitTestHost else { return }
        do {
            try await AppIconClient.setAlternateIcon(choice.alternateIconName)
            iconError = nil
        } catch {
            iconError = error.localizedDescription
        }
    }
}

#if DEBUG
/// UI tests kill the app, and `UserDefaults` may not reach disk in time.
/// The relaunch file is next to the relaunch SwiftData store and is written
/// with an atomic file write. Production launches never read or write it.
nonisolated enum AppearanceRelaunchMirror {
    private static var fileURL: URL {
        UITestLaunch.relaunchStoreURL
            .deletingLastPathComponent()
            .appendingPathComponent("appearance.plist")
    }

    static func reset() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func save(theme: AppColorTheme, icon: AppIconChoice) {
        guard UITestLaunch.usesRelaunchDisk else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let body = ["theme": theme.rawValue, "icon": icon.rawValue]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: body, format: .xml, options: 0) else {
            return
        }
        try? data.write(to: fileURL, options: .atomic)
    }

    static func readIfKeeping() -> (theme: AppColorTheme, icon: AppIconChoice)? {
        guard UITestLaunch.keepsRelaunchStore,
              let data = try? Data(contentsOf: fileURL),
              let body = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String],
              let theme = AppColorTheme(rawValue: body["theme"] ?? ""),
              let icon = AppIconChoice(rawValue: body["icon"] ?? "")
        else { return nil }
        return (theme, icon)
    }
}
#endif

enum AppIconClient {
    @MainActor
    static func setAlternateIcon(_ name: String?) async throws {
        let application = UIApplication.shared
        guard application.supportsAlternateIcons else { return }
        if application.alternateIconName == name { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            application.setAlternateIconName(name) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }
}

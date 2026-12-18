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
        theme = AppearancePreferences.theme(in: defaults)
        icon = AppearancePreferences.icon(in: defaults)
        UpliftPalette.theme = theme
    }

    static func bootstrap() {
        _ = shared
    }

    func select(theme: AppColorTheme) {
        UpliftPalette.theme = theme
        AppearancePreferences.setTheme(theme, in: AppDefaults.local)
        self.theme = theme
    }

    func select(icon: AppIconChoice) {
        AppearancePreferences.setIcon(icon, in: AppDefaults.local)
        self.icon = icon
        Task { await apply(icon) }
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

//  RockCoach accent and Home Screen icon. Local to this app. Not a TestFlight product.

import SwiftUI
import UIKit

enum CoachPalette {
    static var theme: AppColorTheme = .orange
}

@MainActor
@Observable
final class CoachAppearanceStore {
    static let shared = CoachAppearanceStore()

    private(set) var theme: AppColorTheme
    private(set) var icon: AppIconChoice
    var iconError: String?

    private init() {
        let defaults = UserDefaults.standard
        theme = AppearancePreferences.theme(in: defaults)
        icon = AppearancePreferences.icon(in: defaults)
        CoachPalette.theme = theme
    }

    static func bootstrap() {
        _ = shared
    }

    func select(theme: AppColorTheme) {
        CoachPalette.theme = theme
        AppearancePreferences.setTheme(theme, in: .standard)
        self.theme = theme
    }

    func select(icon: AppIconChoice) {
        AppearancePreferences.setIcon(icon, in: .standard)
        self.icon = icon
        Task { await apply(icon) }
    }

    func applyStoredIcon() async {
        await apply(icon)
    }

    private func apply(_ choice: AppIconChoice) async {
        do {
            try await CoachIconClient.setAlternateIcon(choice.alternateIconName)
            iconError = nil
        } catch {
            iconError = error.localizedDescription
        }
    }
}

enum CoachIconClient {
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

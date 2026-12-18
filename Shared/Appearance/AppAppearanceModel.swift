//  Accent themes and Home Screen icon names. The artwork stays on dark slate.
//  Bright ice blue is not a choice. Orange is the primary icon (nil alternate
//  name) because that is the icon Lee chose; the in-app accent matches it
//  until the user picks another theme.

import SwiftUI

enum AppColorTheme: String, CaseIterable, Identifiable, Sendable {
    case orange
    case denim
    case pale
    case green
    case reddish

    static let storageKey = "appColorTheme"
    /// Matches the primary Home Screen icon.
    static let `default` = AppColorTheme.orange

    /// Sampled from the approved icon artwork. Not the old ice blue (`0x5AB8F5`).
    var accentHex: UInt32 {
        switch self {
        case .orange: 0xE88628
        case .denim: 0x3D6DA4
        case .pale: 0xA7B2BB
        case .green: 0x637D57
        case .reddish: 0xA7473B
        }
    }

    /// Label color on an accent fill. Dark on the lighter accents, white on denim and reddish.
    var onAccentHex: UInt32 {
        switch self {
        case .orange, .pale, .green: 0x14181E
        case .denim, .reddish: 0xFFFFFF
        }
    }

    var accentDeepHex: UInt32 {
        func scale(_ shift: UInt32) -> UInt32 {
            let channel = (accentHex >> shift) & 0xFF
            return UInt32((Double(channel) * 0.72).rounded())
        }
        return (scale(16) << 16) | (scale(8) << 8) | scale(0)
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orange: "Orange"
        case .denim: "Denim"
        case .pale: "Pale blue-grey"
        case .green: "Green"
        case .reddish: "Reddish"
        }
    }

    var detail: String {
        switch self {
        case .orange: "Orange on slate"
        case .denim: "Denim on slate"
        case .pale: "Pale blue-grey on slate"
        case .green: "Green on slate"
        case .reddish: "Reddish on slate"
        }
    }

    var accent: Color { Color(hex: accentHex) }
    var accentDeep: Color { Color(hex: accentDeepHex) }
    var onAccent: Color { Color(hex: onAccentHex) }

    static func resolved(_ raw: String?) -> AppColorTheme {
        guard let raw, let theme = AppColorTheme(rawValue: raw) else { return .default }
        return theme
    }
}

enum AppIconChoice: String, CaseIterable, Identifiable, Sendable {
    case orange
    case denim
    case pale
    case green
    case reddish

    static let storageKey = "appIconChoice"
    static let `default` = AppIconChoice.orange

    /// `nil` is the primary icon, orange on slate. The other names match the asset catalog.
    var alternateIconName: String? {
        switch self {
        case .orange: nil
        case .denim: "AppIconDenim"
        case .pale: "AppIconPale"
        case .green: "AppIconGreen"
        case .reddish: "AppIconReddish"
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orange: "Orange"
        case .denim: "Denim"
        case .pale: "Pale blue-grey"
        case .green: "Green"
        case .reddish: "Reddish"
        }
    }

    var detail: String {
        switch self {
        case .orange: "Orange on slate"
        case .denim: "Denim on slate"
        case .pale: "Pale blue-grey on slate"
        case .green: "Green on slate"
        case .reddish: "Reddish on slate"
        }
    }

    static func resolved(_ raw: String?) -> AppIconChoice {
        guard let raw, let icon = AppIconChoice(rawValue: raw) else { return .default }
        return icon
    }

    static func matching(alternateIconName name: String?) -> AppIconChoice {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return .orange }
        return allCases.first { $0.alternateIconName == trimmed } ?? .orange
    }
}

enum AppearancePreferences {
    static func theme(in defaults: UserDefaults) -> AppColorTheme {
        AppColorTheme.resolved(defaults.string(forKey: AppColorTheme.storageKey))
    }

    static func setTheme(_ theme: AppColorTheme, in defaults: UserDefaults) {
        defaults.set(theme.rawValue, forKey: AppColorTheme.storageKey)
        defaults.synchronize()
    }

    static func icon(in defaults: UserDefaults) -> AppIconChoice {
        AppIconChoice.resolved(defaults.string(forKey: AppIconChoice.storageKey))
    }

    static func setIcon(_ icon: AppIconChoice, in defaults: UserDefaults) {
        defaults.set(icon.rawValue, forKey: AppIconChoice.storageKey)
        defaults.synchronize()
    }
}

//  Settings → Appearance. Five accents on the dark slate background, and the
//  same five Home Screen icons. The app does not gain a light appearance.

import SwiftUI

struct AppearanceSettingsView: View {
    @State private var appearance = AppAppearanceStore.shared

    var body: some View {
        List {
            Section {
                Text("\(appearance.theme.detail) · \(appearance.icon.detail)")
                    .font(.uplift.text(15, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier(AccessibilityID.settingsAppearanceSummary)
                    .accessibilityLabel("Current appearance")
                    .accessibilityValue("\(appearance.theme.rawValue) \(appearance.icon.rawValue)")
            }
            .listRowBackground(Color.uplift.surface1)
            Section {
                ForEach(AppColorTheme.allCases) { theme in
                    choiceRow(
                        title: theme.title,
                        detail: theme.detail,
                        swatch: theme.accent,
                        isSelected: appearance.theme == theme,
                        identifier: AccessibilityID.settingsTheme(theme.rawValue)
                    ) {
                        appearance.select(theme: theme)
                    }
                }
            } header: {
                Text("Color")
            } footer: {
                Text("The app stays dark. Orange, denim, pale blue-grey, green, and reddish change the accent.")
            }
            .listRowBackground(Color.uplift.surface1)

            Section {
                ForEach(AppIconChoice.allCases) { icon in
                    choiceRow(
                        title: icon.title,
                        detail: icon.detail,
                        swatch: AppColorTheme(rawValue: icon.rawValue)?.accent ?? Color.uplift.accent,
                        isSelected: appearance.icon == icon,
                        identifier: AccessibilityID.settingsIcon(icon.rawValue)
                    ) {
                        appearance.select(icon: icon)
                    }
                }
            } header: {
                Text("Home screen icon")
            } footer: {
                Text("iOS asks before it changes the icon on your Home Screen.")
            }
            .listRowBackground(Color.uplift.surface1)
        }
        .settingsPage("Appearance")
        .accessibilityIdentifier(AccessibilityID.settingsAppearancePage)
        .alert(
            "Icon wasn’t changed",
            isPresented: Binding(
                get: { appearance.iconError != nil },
                set: { if !$0 { appearance.iconError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appearance.iconError ?? "")
        }
    }

    private func choiceRow(
        title: String,
        detail: String,
        swatch: Color,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Circle()
                    .fill(swatch)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().strokeBorder(Color.uplift.hairlineStrong, lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.uplift.text(16, weight: .semibold))
                        .foregroundStyle(Color.uplift.fg)
                    Text(detail)
                        .font(.uplift.text(13, weight: .regular))
                        .foregroundStyle(Color.uplift.fgMuted)
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.uplift.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(detail)
        .accessibilityValue(isSelected ? "selected" : "unselected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

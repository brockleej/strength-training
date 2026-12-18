//  Appearance sheet on the roster. Same five slate themes and icons as RockLog.

import SwiftUI

struct CoachAppearanceView: View {
    @State private var appearance = CoachAppearanceStore.shared

    var body: some View {
        List {
            Section {
                ForEach(AppColorTheme.allCases) { theme in
                    choiceRow(
                        title: theme.title,
                        detail: theme.detail,
                        swatch: theme.accent,
                        isSelected: appearance.theme == theme,
                        identifier: "coach.theme.\(theme.rawValue)"
                    ) {
                        appearance.select(theme: theme)
                    }
                }
            } header: {
                Text("Color")
            } footer: {
                Text("RockCoach stays dark. Orange, denim, pale blue-grey, green, and reddish change the accent.")
            }
            .listRowBackground(Color.coach.surface)

            Section {
                ForEach(AppIconChoice.allCases) { icon in
                    choiceRow(
                        title: icon.title,
                        detail: icon.detail,
                        swatch: AppColorTheme(rawValue: icon.rawValue)?.accent ?? Color.coach.accent,
                        isSelected: appearance.icon == icon,
                        identifier: "coach.icon.\(icon.rawValue)"
                    ) {
                        appearance.select(icon: icon)
                    }
                }
            } header: {
                Text("Home screen icon")
            } footer: {
                Text("iOS asks before it changes the icon on your Home Screen.")
            }
            .listRowBackground(Color.coach.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Color.coach.bg)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("coach.appearance.page")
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.coach.fg)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.coach.muted)
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.coach.accent)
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

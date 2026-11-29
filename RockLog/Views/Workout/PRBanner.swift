//  Small banner on Focus when a logged set breaks the lift's all-time
//  estimated-1RM record. It sits under the header, covers no buttons, and
//  goes away on its own after a few seconds or when tapped. It replaced the
//  full-screen fireworks (Nov 29). PR detection itself is unchanged.

import SwiftUI

/// Text for the PR banner. Pure, so a unit test can check it.
enum PRBannerCopy {
    /// How long the banner stays before it hides itself.
    static let visibleSeconds: Double = 4

    static func title(_ context: PRCelebrationContext) -> String {
        "New PR · \(context.exerciseName)"
    }

    /// "120 lb × 5 · +20 lb". The gain is weight when the bar got heavier,
    /// otherwise the estimated 1RM gain (a rep PR at the same weight).
    static func detail(_ context: PRCelebrationContext) -> String {
        "\(StepperLogic.format(context.weight)) lb × \(context.reps) · \(gain(context))"
    }

    static func gain(_ context: PRCelebrationContext) -> String {
        if context.weightDelta > 0 {
            return "+\(StepperLogic.format(context.weightDelta)) lb"
        }
        let e1rmDelta = context.e1RM - E1RM.estimate(
            weightLbs: context.previousWeight, reps: context.previousReps
        )
        return "+\(StepperLogic.format(e1rmDelta)) lb est. 1RM"
    }

    static func accessibilityLabel(_ context: PRCelebrationContext) -> String {
        "Personal record. \(context.exerciseName), \(StepperLogic.format(context.weight)) pounds for \(context.reps) reps. "
            + "Previous best \(StepperLogic.format(context.previousWeight)) pounds for \(context.previousReps) reps, \(context.previousDateLabel)."
    }
}

struct PRBanner: View {
    let context: PRCelebrationContext
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: 10) {
                Image(systemName: "trophy.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.uplift.pr)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.uplift.pr.opacity(0.18)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(PRBannerCopy.title(context))
                        .font(.uplift.text(14, weight: .semibold))
                        .foregroundStyle(Color.uplift.fg)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(PRBannerCopy.detail(context))
                        .font(.uplift.mono(12, weight: .semibold))
                        .foregroundStyle(Color.uplift.up)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.uplift.fgMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.uplift.surface1)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.uplift.pr.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PRBannerCopy.accessibilityLabel(context))
        .accessibilityHint("Tap to hide")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(AccessibilityID.focusPRBanner)
        .onAppear { HapticService.workoutCompleted() }
    }
}

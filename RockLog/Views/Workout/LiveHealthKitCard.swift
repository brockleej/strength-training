import SwiftUI

/// HealthKitCard fed by the live workout service. Renders only while a
/// HealthKit session is active or has accumulated time (same visibility
/// rule as the old metrics banner). The @Observable service already ticks
/// elapsedSeconds/heartRate/activeCalories once per second, so reading them
/// here re-renders the card without any extra clock.
struct LiveHealthKitCard: View {
    let service: HealthKitWorkoutService

    var body: some View {
        if service.isSessionActive || service.elapsedSeconds > 0 {
            HealthKitCard(
                bpm: service.heartRate.map { Int($0.rounded()) },
                kcal: Int(service.activeCalories.rounded()),
                elapsed: WorkoutFormat.elapsed(service.elapsedSeconds)
            )
        }
    }
}

/// One-line heart rate and elapsed time for the Focus header (Nov 29 declutter).
/// Same visibility rule as the card. Calories stay on the workout list card.
struct LiveHealthKitChip: View {
    let service: HealthKitWorkoutService
    var compact = false

    var body: some View {
        if service.isSessionActive || service.elapsedSeconds > 0 {
            let bpm = service.heartRate.map { String(Int($0.rounded())) } ?? "—"
            let elapsed = WorkoutFormat.elapsed(service.elapsedSeconds)
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.uplift.ahRed)
                Text(bpm)
                    .font(.uplift.mono(12, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
                if !compact {
                    Text(elapsed)
                        .font(.uplift.mono(12, weight: .medium))
                        .foregroundStyle(Color.uplift.fgMuted)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.uplift.ahGreen.opacity(0.12)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heart rate \(bpm) beats per minute, workout time \(elapsed)")
            .accessibilityIdentifier(AccessibilityID.focusHeartRate)
        }
    }
}

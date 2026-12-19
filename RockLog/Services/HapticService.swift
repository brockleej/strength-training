import UIKit
import CoreHaptics

enum HapticService {

    // MARK: - Standard Haptics

    static func setLogged() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }

    static func success() {
        notificationOccurred(.success)
    }

    /// Tests replace this. Production plays the system notification haptic.
    static var notificationOccurred: (UINotificationFeedbackGenerator.FeedbackType) -> Void = { type in
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }

    static func stepperTick() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    static func swipeToDelete() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
    }

    // MARK: - Custom Pattern (Workout Completed)

    /// Pocket-strength buzz at the end of a rest (Lee t365u): three full-strength
    /// sharp taps, then a short full-strength buzz, so it reads as "rest is over"
    /// and not as a logged set.
    static func restFinished() {
        play(restFinishedEvents, fallback: { fallbackWorkoutCompleted() })
    }

    static let restFinishedEvents: [CHHapticEvent] = [
        transient(intensity: 1.0, sharpness: 1.0, at: 0),
        transient(intensity: 1.0, sharpness: 1.0, at: 0.14),
        transient(intensity: 1.0, sharpness: 1.0, at: 0.28),
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.6),
            ],
            relativeTime: 0.42,
            duration: 0.35
        ),
    ]

    private static func transient(intensity: Float, sharpness: Float, at time: TimeInterval) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: time
        )
    }

    /// Held for the life of the app. A local engine was released when the function
    /// returned, which can cut a pattern short before it plays.
    private static var engine: CHHapticEngine?

    private static func play(_ events: [CHHapticEvent], fallback: @MainActor () -> Void) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallback()
            return
        }
        do {
            let engine = try self.engine ?? CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.resetHandler = { [weak engine] in try? engine?.start() }
            self.engine = engine
            try engine.start()
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            self.engine = nil
            fallback()
        }
    }

    static func restWarningTap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred(intensity: 0.6)
    }

    static func workoutCompleted() {
        play([
            transient(intensity: 0.8, sharpness: 0.5, at: 0),
            transient(intensity: 1.0, sharpness: 0.7, at: 0.12),
            transient(intensity: 1.0, sharpness: 1.0, at: 0.24),
        ], fallback: { fallbackWorkoutCompleted() })
    }

    private static func fallbackWorkoutCompleted() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.15) {
                generator.notificationOccurred(.success)
            }
        }
    }
}

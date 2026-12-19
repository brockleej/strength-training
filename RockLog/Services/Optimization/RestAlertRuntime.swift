//  Applies a rest-alert decision: haptic, ducked chirp, one Live Activity,
//  one backup notification. A failed Live Activity does not become a banner.

import Foundation
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif
#if canImport(CallKit)
import CallKit
#endif

enum RestAlertRuntime {
    static func apply(_ effects: RestAlertEffects, exerciseName: String) {
        if effects.strongHaptic { HapticService.restFinished() }
        if let beep = effects.countdownBeep {
            RestTimerSoundService.playCountdownTick(remainingWholeSeconds: beep)
        }
        if effects.lightTap { HapticService.restWarningTap() }
        if effects.playChirp {
            RestTimerSoundService.playChirp(duck: effects.duck)
        }
        if effects.stopChirp { RestTimerSoundService.stopChirp() }
        if effects.unduck && !effects.playChirp { RestTimerSoundService.endDuck() }
        if let end = effects.updateActivityEnd {
            RestActivityController.upsert(name: exerciseName, end: end)
        }
        if effects.endActivity { RestActivityController.endAll() }
        if effects.cancelBackup { RestTimerNotificationScheduler.cancelBackup() }
        if let date = effects.scheduleBackupAt, RestAlertPreferences.endAlert != .off {
            RestTimerNotificationScheduler.armBackup(at: date, exerciseName: exerciseName)
        }
    }

    /// True only while RockLog is on screen. A live HealthKit workout keeps the app
    /// running with the phone locked, so the rest ticks keep coming. This used to be
    /// hard-coded true: with the phone in a pocket the app ducked other audio for a
    /// countdown beep it could not play in the background, then cancelled the end
    /// notification, so nothing was heard (1.2 bug, Lee Nov 9 2026). Off screen,
    /// the policy now leaves audio alone and lets the "Rest is over" notification sound.
    /// Tests replace this.
    static var isAppActive: () -> Bool = {
        UIApplication.shared.applicationState == .active
    }

    /// Where a rest's outside pieces are torn down. Tests swap in a recorder.
    static var teardown: RestTeardownPerforming = SystemRestTeardown()

    /// Ends a rest everywhere outside the view model: the pending "Rest is over"
    /// notification, any Live Activity, and (when asked) the chirp and its duck.
    /// Finish, cancel, delete, history edits and restore all come through here.
    /// Before this they only cleared the on-screen countdown, so the end
    /// notification still fired after Finish (Lee t365u, Nov 30 2026).
    static func endRest(stopSound: Bool = true) {
        teardown.cancelEndNotification()
        teardown.endLiveActivities()
        if stopSound { teardown.stopSound() }
    }

    static func tickContext(now: Date) -> RestAlertPolicy.Tick {
        RestAlertPolicy.Tick(
            now: now,
            soundEnabled: RestTimerPreferences.isSoundEnabled,
            tapAtTenEnabled: FixedSettings.restTapAtTen,
            callConnected: RestCallMonitor.shared.hasConnectedCall,
            liveActivitiesAvailable: RestActivityController.areAvailable,
            notificationPermissionDenied: false,
            appIsActive: isAppActive(),
            endAlert: RestAlertPreferences.endAlert
        )
    }
}

protocol RestTeardownPerforming: AnyObject {
    func cancelEndNotification()
    func endLiveActivities()
    func stopSound()
}

final class SystemRestTeardown: RestTeardownPerforming {
    func cancelEndNotification() { RestTimerNotificationScheduler.cancelBackup() }
    func endLiveActivities() { RestActivityController.endAll() }
    func stopSound() { RestTimerSoundService.stopChirp() }
}

enum RestActivityController {
    static var areAvailable: Bool {
        guard FeatureFlags.liveActivity else { return false }
        #if canImport(ActivityKit)
        if #available(iOS 16.2, *) { return ActivityAuthorizationInfo().areActivitiesEnabled }
        #endif
        return false
    }

    static func upsert(name: String, end: Date) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let state = RestActivityAttributes.ContentState(rangeStart: .now, endDate: end)
        if let current = Activity<RestActivityAttributes>.activities.first {
            if current.content.state.endDate == end, current.attributes.exerciseName == name { return }
            // staleDate is the rest end. Past that, the system may mark the activity stale.
            Task { await current.update(ActivityContent(state: state, staleDate: end)) }
            return
        }
        let attributes = RestActivityAttributes(exerciseName: name)
        do {
            _ = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: end),
                pushType: nil
            )
        } catch {
            // The in-app countdown stays. Do not post a per-second banner.
        }
        #endif
    }

    static func endAll() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        for activity in Activity<RestActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        #endif
    }
}

#if canImport(CallKit)
nonisolated final class RestCallMonitor: NSObject, CXCallObserverDelegate {
    static let shared = RestCallMonitor()

    private let observer = CXCallObserver()
    private let lock = NSLock()
    private var connected = false
    nonisolated(unsafe) var onChange: (() -> Void)?

    var hasConnectedCall: Bool {
        get { lock.withLock { connected } }
        set { lock.withLock { connected = newValue } }
    }

    func start() {
        observer.setDelegate(self, queue: .main)
        refresh(observer)
    }

    func callObserver(_ observer: CXCallObserver, callChanged call: CXCall) {
        refresh(observer)
        onChange?()
    }

    private func refresh(_ observer: CXCallObserver) {
        hasConnectedCall = observer.calls.contains { !$0.hasEnded && $0.hasConnected }
    }
}
#else
final class RestCallMonitor: NSObject {
    static let shared = RestCallMonitor()
    var hasConnectedCall = false
    var onChange: (() -> Void)?
    func start() {}
}
#endif

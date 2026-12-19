//  Lee t365u (Nov 30 2026, on 1.2.3 (1)): "the timer continues after workout is
//  finished" and "the timer is not very loud". Finish, discard, delete, history
//  edits and restore must end a rest everywhere; the rest-done cue ducks other
//  audio and hands it back. Synthetic data only.

import XCTest
import SwiftData
import AVFoundation
import CoreHaptics
import UserNotifications
@testable import RockLog

final class RecordingRestTeardown: RestTeardownPerforming {
    var calls: [String] = []
    func cancelEndNotification() { calls.append("notification") }
    func endLiveActivities() { calls.append("activity") }
    func stopSound() { calls.append("sound") }
}

final class FakeRestNotificationCenter: RestNotificationCentering {
    var pending: [String: UNNotificationRequest] = [:]
    var delivered: Set<String> = []
    func add(_ request: UNNotificationRequest) { pending[request.identifier] = request }
    func removePending(_ identifiers: [String]) { identifiers.forEach { pending[$0] = nil } }
    func removeDelivered(_ identifiers: [String]) { delivered.subtract(identifiers) }
}

@MainActor
final class RestTimerFinishTests: RockLogStoreTestCase {

    // MARK: - Fixtures

    private func liveWorkout(_ name: String = "Synthetic Curl") throws -> (WorkoutViewModel, WorkoutSession) {
        let context = container.mainContext
        let exercise = Exercise.make(name: name, dayType: .arms, muscleGroup: "Biceps", sortOrder: 0)
        let session = WorkoutSession(dayType: .arms)
        let record = ExerciseRecord(trainingMode: .highWeightLowReps, sortOrder: 0)
        record.exercise = exercise
        record.session = session
        session.exerciseRecords = [record]
        let set = SetRecord(setNumber: 1, weightLbs: 30, reps: 10)
        set.exerciseRecord = record
        record.sets = [set]
        context.insert(exercise)
        context.insert(session)
        context.insert(record)
        context.insert(set)
        try context.save()
        let service = HealthKitWorkoutService()
        service.endWorkoutOverride = { nil }
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: service))
        vm.activeSession = session
        return (vm, session)
    }

    /// Swaps in recorders for the whole test and puts the real ones back afterwards.
    private func installFakes() -> (RecordingRestTeardown, () -> Void) {
        let teardown = RecordingRestTeardown()
        let savedTeardown = RestAlertRuntime.teardown
        let savedActive = RestAlertRuntime.isAppActive
        RestAlertRuntime.teardown = teardown
        RestAlertRuntime.isAppActive = { false }
        return (teardown, {
            RestAlertRuntime.teardown = savedTeardown
            RestAlertRuntime.isAppActive = savedActive
        })
    }

    private func installFakeCenter() -> (FakeRestNotificationCenter, () -> Void) {
        let center = FakeRestNotificationCenter()
        let savedCenter = RestTimerNotificationScheduler.center
        let savedAlert = AppDefaults.local.string(forKey: RestAlertPreferences.endAlertKey)
        let savedActive = RestAlertRuntime.isAppActive
        RestTimerNotificationScheduler.center = center
        RestAlertPreferences.endAlert = .chirp
        RestAlertRuntime.isAppActive = { false }
        return (center, {
            RestTimerNotificationScheduler.center = savedCenter
            AppDefaults.local.set(savedAlert, forKey: RestAlertPreferences.endAlertKey)
            RestAlertRuntime.isAppActive = savedActive
        })
    }

    private func assertRestFullyEnded(_ vm: WorkoutViewModel, _ teardown: RecordingRestTeardown,
                                      file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(vm.isResting, "in-app countdown still running", file: file, line: line)
        XCTAssertNil(vm.restEndDate, file: file, line: line)
        XCTAssertNil(vm.circuitBreak, file: file, line: line)
        XCTAssertTrue(teardown.calls.contains("notification"), "end notification not removed", file: file, line: line)
        XCTAssertTrue(teardown.calls.contains("activity"), "Live Activity not ended", file: file, line: line)
        XCTAssertTrue(teardown.calls.contains("sound"), "chirp / duck not stopped", file: file, line: line)
    }

    // MARK: - Finish, discard, delete

    func test_finishWhileResting_endsTimer_notification_activity_andSound() throws {
        let (teardown, restore) = installFakes()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 90)
        XCTAssertTrue(vm.isResting)
        teardown.calls.removeAll()

        vm.finishSession()

        assertRestFullyEnded(vm, teardown)
    }

    /// The real bug: every rest arms a "Rest is over" notification. Finish used to
    /// leave it pending, so it sounded after the workout was over.
    func test_finishWhileResting_removesThePendingRestIsOverNotification() throws {
        let (center, restore) = installFakeCenter()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 90)
        XCTAssertNotNil(center.pending[RestTimerNotificationScheduler.backupID], "rest start arms the end notification")

        vm.finishSession()

        XCTAssertTrue(center.pending.isEmpty, "still pending after Finish: \(center.pending.keys)")
    }

    func test_endNotification_usesTheBundledChirpSound() throws {
        let (center, restore) = installFakeCenter()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 60)
        let request = try XCTUnwrap(center.pending[RestTimerNotificationScheduler.backupID])
        XCTAssertEqual(request.content.body, "Rest is over")
        XCTAssertNotNil(request.content.sound)
        XCTAssertNotNil(Bundle.main.url(forResource: "rest-done", withExtension: "wav"),
                        "rest-done.wav must ship in the app bundle for the notification sound")
        vm.skipRest()
    }

    func test_discardWhileResting_endsEverything() throws {
        let (teardown, restore) = installFakes()
        defer { restore() }
        let (vm, session) = try liveWorkout()
        vm.startRest(seconds: 90)
        teardown.calls.removeAll()

        vm.suspendSession()
        vm.cancelSuspendedSession()

        XCTAssertTrue(session.isDeleted || vm.activeSession == nil)
        assertRestFullyEnded(vm, teardown)
    }

    func test_discardAndStartAnother_endsTheOldRest() throws {
        let (teardown, restore) = installFakes()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 90)
        teardown.calls.removeAll()

        vm.suspendSession()
        vm.abandonSuspendedAndStart(dayType: .arms)

        assertRestFullyEnded(vm, teardown)
    }

    func test_deleteViaDiscard_removesPendingNotification() throws {
        let (center, restore) = installFakeCenter()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 45)
        XCTAssertFalse(center.pending.isEmpty)

        vm.suspendSession()
        vm.cancelSuspendedSession()

        XCTAssertTrue(center.pending.isEmpty)
    }

    func test_restoreAndHistoryEdit_endTheRest() throws {
        let (teardown, restore) = installFakes()
        defer { restore() }
        let (vm, session) = try liveWorkout()

        vm.startRest(seconds: 90)
        teardown.calls.removeAll()
        vm.resetAfterStoreReplace()
        assertRestFullyEnded(vm, teardown)

        vm.activeSession = nil
        session.isCompleted = true
        vm.startRest(seconds: 90)
        teardown.calls.removeAll()
        vm.reopenSessionForEditing(session)
        assertRestFullyEnded(vm, teardown)
    }

    /// Finish ends the rest once; a rest-done tick can no longer fire afterwards.
    func test_noRestDoneAlertAfterFinish() async throws {
        let (teardown, restore) = installFakes()
        defer { restore() }
        let (vm, _) = try liveWorkout()
        vm.startRest(seconds: 1)
        vm.finishSession()
        teardown.calls.removeAll()
        try await Task.sleep(for: .milliseconds(1_400))
        XCTAssertFalse(vm.isResting)
        XCTAssertTrue(teardown.calls.isEmpty, "nothing rest-related runs after Finish: \(teardown.calls)")
    }

    // MARK: - Relaunch

    func test_relaunchWithNoOpenWorkout_clearsALeftoverEndNotification() throws {
        let (center, restore) = installFakeCenter()
        defer { restore() }
        center.add(UNNotificationRequest(identifier: RestTimerNotificationScheduler.backupID,
                                         content: UNMutableNotificationContent(), trigger: nil))
        let service = HealthKitWorkoutService()
        _ = holdWorkoutViewModel(WorkoutViewModel(modelContext: container.mainContext, healthKitService: service))
        XCTAssertTrue(center.pending.isEmpty, "a finished workout's rest alert survived the relaunch")
    }

    func test_relaunchMidWorkout_keepsTheEndNotification() throws {
        let (center, restore) = installFakeCenter()
        defer { restore() }
        let context = container.mainContext
        let session = WorkoutSession(dayType: .arms)
        context.insert(session)
        try context.save()
        center.add(UNNotificationRequest(identifier: RestTimerNotificationScheduler.backupID,
                                         content: UNMutableNotificationContent(), trigger: nil))
        let service = HealthKitWorkoutService()
        service.endWorkoutOverride = { nil }
        let vm = holdWorkoutViewModel(WorkoutViewModel(modelContext: context, healthKitService: service))
        XCTAssertEqual(vm.activeSession?.id, session.id)
        XCTAssertNotNil(center.pending[RestTimerNotificationScheduler.backupID],
                        "a rest from a workout that is still open keeps its alert")
    }

    // MARK: - Loudness

    func test_audioSession_isPlayback_mixes_andDucksForTheChirp() {
        XCTAssertEqual(SystemAudioSession.category, .playback)
        let ducking = SystemAudioSession.categoryOptions(duck: true)
        XCTAssertTrue(ducking.contains(.duckOthers))
        XCTAssertTrue(ducking.contains(.mixWithOthers), "an audiobook must keep playing, only lower")
        XCTAssertFalse(ducking.contains(.interruptSpokenAudioAndMixWithOthers), "never pause the audiobook")
        XCTAssertFalse(SystemAudioSession.categoryOptions(duck: false).contains(.duckOthers))
        XCTAssertTrue(SystemAudioSession.activationOptions(notifyOthers: true).contains(.notifyOthersOnDeactivation))
    }

    func test_chirp_ducksFirst_thenDeactivatesWithNotifyOthers() async throws {
        let fake = RecordingAudioSession()
        let previous = RestTimerSoundService.swapSessionForTesting(fake)
        defer { _ = RestTimerSoundService.swapSessionForTesting(previous) }

        RestTimerSoundService.playChirp(duck: true)
        RestTimerSoundService.waitForAudioQueueForTesting()
        XCTAssertEqual(fake.calls.prefix(2), ["category duck=true", "active=true notify=false"],
                       "the duck is on before the first note")

        let wait = RestTimerSoundService.duckLeadIn + RestTimerSoundService.chirpLength
            + RestTimerSoundService.duckTail + 0.5
        try await Task.sleep(for: .seconds(wait))
        RestTimerSoundService.waitForAudioQueueForTesting()
        XCTAssertEqual(fake.calls.last { $0.hasPrefix("active=") }, "active=false notify=true",
                       "the audiobook comes back to full volume afterwards")
        XCTAssertEqual(fake.calls.last, "category duck=false", "no duck is left in place")
    }

    func test_stopChirp_duringLeadIn_neverPlaysOrReducksLater() async throws {
        let fake = RecordingAudioSession()
        let previous = RestTimerSoundService.swapSessionForTesting(fake)
        defer { _ = RestTimerSoundService.swapSessionForTesting(previous) }

        RestTimerSoundService.playChirp(duck: true)
        RestTimerSoundService.stopChirp()
        RestTimerSoundService.waitForAudioQueueForTesting()
        let afterStop = fake.calls
        XCTAssertEqual(afterStop.last { $0.hasPrefix("active=") }, "active=false notify=true")

        try await Task.sleep(for: .seconds(RestTimerSoundService.duckLeadIn + RestTimerSoundService.chirpLength + 0.6))
        RestTimerSoundService.waitForAudioQueueForTesting()
        XCTAssertEqual(fake.calls, afterStop, "a stopped chirp does nothing later")
    }

    func test_chirp_isFullLevel_longerAndBrighterThanBefore() {
        let samples = RestTimerSoundService.chirpSamples(sampleRate: 44_100)
        let peak = samples.map(abs).max() ?? 0
        XCTAssertGreaterThan(peak, 0.9, "full player level (old chirp peaked at 0.65)")
        XCTAssertLessThanOrEqual(peak, 1.0, "no clipping")
        XCTAssertGreaterThanOrEqual(RestTimerSoundService.chirpLength, 0.8, "old chirp was about 0.5 s")
        XCTAssertEqual(Double(samples.count) / 44_100, RestTimerSoundService.chirpLength, accuracy: 0.01)
        XCTAssertEqual(RestTimerSoundService.chirpNotes.count, 3)
        XCTAssertTrue(RestTimerSoundService.chirpNotes.allSatisfy { $0.frequency >= 1_500 })
        let rms = sqrt(samples.map { $0 * $0 }.reduce(0, +) / Float(samples.count))
        XCTAssertGreaterThan(rms, 0.3, "loud enough on average, not just one peak")
    }

    func test_restFinishedHaptic_isFullStrength() {
        let events = HapticService.restFinishedEvents
        XCTAssertEqual(events.count, 4)
        for event in events {
            let intensity = event.eventParameters.first { $0.parameterID == .hapticIntensity }?.value
            XCTAssertEqual(intensity, 1.0)
        }
        XCTAssertTrue(events.contains { $0.type == .hapticContinuous })
    }
}

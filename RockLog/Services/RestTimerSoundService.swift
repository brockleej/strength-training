//  The end chirp plays while the app is on screen. There is no silent
//  keep-alive loop: that pattern is an App Review risk. When the app is
//  not on screen, the end-time local notification is the alert.

import AVFoundation
import AudioToolbox
import UIKit

/// The two AVAudioSession calls the rest timer makes. A seam so tests can check
/// the teardown without real audio.
nonisolated protocol AudioSessionControlling: AnyObject, Sendable {
    func setCategory(duck: Bool) throws
    func setActive(_ active: Bool, notifyOthers: Bool) throws
}

nonisolated final class SystemAudioSession: AudioSessionControlling, @unchecked Sendable {
    /// Playback, so the chirp plays with the ringer switch on silent. It mixes with
    /// an audiobook or music and, while ducking, lowers it instead of stopping it.
    static let category: AVAudioSession.Category = .playback

    static func categoryOptions(duck: Bool) -> AVAudioSession.CategoryOptions {
        var options: AVAudioSession.CategoryOptions = [.mixWithOthers]
        if duck { options.insert(.duckOthers) }
        return options
    }

    /// Deactivating with this option is what tells a paused or ducked app to come back.
    static func activationOptions(notifyOthers: Bool) -> AVAudioSession.SetActiveOptions {
        notifyOthers ? [.notifyOthersOnDeactivation] : []
    }

    func setCategory(duck: Bool) throws {
        try AVAudioSession.sharedInstance().setCategory(Self.category, mode: .default, options: Self.categoryOptions(duck: duck))
    }

    func setActive(_ active: Bool, notifyOthers: Bool) throws {
        try AVAudioSession.sharedInstance().setActive(active, options: Self.activationOptions(notifyOthers: notifyOthers))
    }
}

/// Session activate/deactivate can block, so it runs on one serial queue, in order,
/// never on the main thread.
nonisolated enum AudioSessionGate {
    static let queue = DispatchQueue(label: "rocklog.rest-audio-session", qos: .userInitiated)
    nonisolated(unsafe) static var session: AudioSessionControlling = SystemAudioSession()

    static func apply(duck: Bool) {
        queue.async {
            do {
                try session.setCategory(duck: duck)
                try session.setActive(true, notifyOthers: false)
            } catch {
                // Tone path may still work; otherwise we fall back to system sound.
            }
        }
    }

    /// Drop the duck: deactivating with notifyOthersOnDeactivation is what lets an
    /// audiobook or music come back up. Then leave a plain mixing category in place.
    static func release() {
        queue.async {
            try? session.setActive(false, notifyOthers: true)
            try? session.setCategory(duck: false)
        }
    }
}

enum RestTimerSoundService {

    /// Seconds remaining that receive a countdown tick (inclusive).
    static let tickWindow = 5

    private static let sampleRate = 44_100.0
    private static var engine: AVAudioEngine?
    private static var player: AVAudioPlayerNode?
    private static var monoFormat: AVAudioFormat?
    private static var didConfigureSession = false

    // MARK: - Public

    /// Warm audio session when rest starts (works with ringer off; mixes with music).
    static func prepareIfNeeded() {
        guard RestTimerPreferences.isSoundEnabled else { return }
        configureSessionIfNeeded()
        _ = sharedPlayer()
    }

    /// One short beep for 5…1 when End alert is "5-second countdown beeps".
    /// On screen only (the policy checks), ducks other audio, then lets it back up.
    /// There is still no background keep-alive (ab12c88 / c0ffab3).
    static func playCountdownTick(remainingWholeSeconds: Int) {
        guard (1...tickWindow).contains(remainingWholeSeconds) else { return }
        configureSession(duck: true)
        // Rising pitch toward zero, like the 1.0 build.
        let pitches: [Double] = [740, 830, 932, 1047, 1175]
        let index = max(0, min(tickWindow - 1, tickWindow - remainingWholeSeconds))
        playTone(frequency: pitches[index], duration: 0.08, volume: 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { endDuck() }
    }

    // MARK: - Rest-done chirp

    /// One note of the rest-done chirp.
    nonisolated struct ChirpNote: Equatable, Sendable {
        var frequency: Double
        var start: TimeInterval
        var duration: TimeInterval
    }

    /// Lee t365u (Nov 30 2026): "the timer is not very loud". The old cue was two
    /// soft sine notes (880 / 1175 Hz at 55-65 % level, about 0.5 s), and it began
    /// before an audiobook had ducked. Now: three bright notes, short-short-long,
    /// in the 1.5-2.1 kHz band where hearing is most sensitive and a narrator's
    /// voice is weakest, with an overtone, at full player level, about 0.85 s.
    /// The same notes are in `rest-done.wav`, the locked-phone notification sound.
    static let chirpNotes: [ChirpNote] = [
        ChirpNote(frequency: 1568, start: 0.00, duration: 0.14),
        ChirpNote(frequency: 1568, start: 0.20, duration: 0.14),
        ChirpNote(frequency: 2093, start: 0.40, duration: 0.45),
    ]
    /// Peak sample level. Full scale less a little headroom so it never clips.
    static let chirpPeak: Float = 0.97
    /// Ducking takes a moment to lower other audio. Wait this long before the first note.
    static let duckLeadIn: TimeInterval = 0.18
    /// Keep other audio ducked this long after the last note, then let it back up.
    static let duckTail: TimeInterval = 0.25

    static var chirpLength: TimeInterval {
        chirpNotes.map { $0.start + $0.duration }.max() ?? 0
    }

    /// Bumped by `stopChirp`, so a chirp waiting out the duck lead-in never plays
    /// after a finish, skip or call.
    private static var chirpGeneration = 0

    /// The rest-done chirp as mono samples. Pure, so tests can check level and length.
    static func chirpSamples(sampleRate: Double = 44_100) -> [Float] {
        let total = Int(sampleRate * (chirpNotes.map { $0.start + $0.duration }.max() ?? 0))
        var samples = [Float](repeating: 0, count: max(0, total))
        let twoPi = 2.0 * Double.pi
        for note in chirpNotes {
            let first = Int(sampleRate * note.start)
            let count = Int(sampleRate * note.duration)
            let attack = 0.006
            let release = min(0.06, note.duration * 0.4)
            for i in 0..<count where first + i < samples.count {
                let t = Double(i) / sampleRate
                let envelope: Double
                if t < attack {
                    envelope = t / attack
                } else if t > note.duration - release {
                    envelope = max(0, (note.duration - t) / release)
                } else {
                    envelope = 1
                }
                // Fundamental plus a quieter octave: brighter and easier to pick out.
                let wave = sin(twoPi * note.frequency * t) + 0.3 * sin(twoPi * 2 * note.frequency * t)
                samples[first + i] = Float(wave / 1.3 * envelope)
            }
        }
        let peak = samples.map(abs).max() ?? 0
        guard peak > 0 else { return samples }
        let gain = chirpPeak / peak
        return samples.map { $0 * gain }
    }

    private static var cachedChirp: [Float]?

    /// One chirp at zero. The caller decides whether a call or the sound switch forbids it.
    /// With `duck`, other audio (an audiobook, music) is lowered first, the chirp plays,
    /// then the session is deactivated with notifyOthersOnDeactivation so it comes back.
    static func playChirp(duck: Bool) {
        configureSession(duck: duck)
        chirpGeneration &+= 1
        let generation = chirpGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + (duck ? duckLeadIn : 0)) {
            guard generation == chirpGeneration else { return }
            let samples = cachedChirp ?? chirpSamples(sampleRate: sampleRate)
            cachedChirp = samples
            playSamples(samples)
            DispatchQueue.main.asyncAfter(deadline: .now() + chirpLength + duckTail) {
                guard generation == chirpGeneration else { return }
                if duck { endDuck() }
            }
        }
    }

    static func stopChirp() {
        chirpGeneration &+= 1
        player?.stop()
        endDuck()
    }

    // MARK: - Session / engine

    /// Ducking is only for the chirp, then it comes off. There is no keep-alive.
    static func configureSession(duck: Bool) {
        didConfigureSession = true
        AudioSessionGate.apply(duck: duck)
    }

    /// Pause the tone engine (a running engine blocks deactivation), then
    /// deactivate with notifyOthersOnDeactivation so other audio comes back up.
    /// The next tone restarts the engine.
    static func endDuck() {
        if let engine, engine.isRunning { engine.pause() }
        AudioSessionGate.release()
    }

    #if DEBUG
    /// Tests swap in a recording session. Returns the one it replaced.
    @discardableResult
    static func swapSessionForTesting(_ session: AudioSessionControlling) -> AudioSessionControlling {
        AudioSessionGate.queue.sync {
            let old = AudioSessionGate.session
            AudioSessionGate.session = session
            return old
        }
    }

    static func waitForAudioQueueForTesting() {
        AudioSessionGate.queue.sync {}
    }
    #endif

    private static func playSamples(_ samples: [Float]) {
        guard let (engine, player, format) = sharedPlayer() else {
            AudioServicesPlaySystemSound(1005)
            return
        }
        if !engine.isRunning {
            try? engine.start()
            player.play()
        }
        let frameCount = AVAudioFrameCount(samples.count)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let data = buffer.floatChannelData?[0]
        else {
            AudioServicesPlaySystemSound(1005)
            return
        }
        buffer.frameLength = frameCount
        samples.withUnsafeBufferPointer { source in
            data.update(from: source.baseAddress!, count: samples.count)
        }
        player.volume = 1
        engine.mainMixerNode.outputVolume = 1
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    private static func configureSessionIfNeeded() {
        if !didConfigureSession { configureSession(duck: false) }
    }

    private static func sharedPlayer() -> (AVAudioEngine, AVAudioPlayerNode, AVAudioFormat)? {
        if let engine, let player, let monoFormat {
            return (engine, player, monoFormat)
        }
        let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: mono)
        do {
            try engine.start()
            player.play()
            self.engine = engine
            self.player = player
            self.monoFormat = mono
            return (engine, player, mono)
        } catch {
            self.engine = nil
            self.player = nil
            self.monoFormat = nil
            return nil
        }
    }

    private static func playTone(frequency: Double, duration: TimeInterval, volume: Float) {
        guard let (engine, player, format) = sharedPlayer() else {
            AudioServicesPlaySystemSound(1104)
            return
        }
        if !engine.isRunning {
            try? engine.start()
            player.play()
        }

        let frameCount = AVAudioFrameCount(sampleRate * duration)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let data = buffer.floatChannelData?[0]
        else {
            AudioServicesPlaySystemSound(1104)
            return
        }
        buffer.frameLength = frameCount

        let twoPi = 2.0 * Double.pi
        let attack = min(0.008, duration * 0.2)
        let release = min(0.02, duration * 0.35)
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let envelope: Double
            if t < attack {
                envelope = t / attack
            } else if t > duration - release {
                envelope = max(0, (duration - t) / release)
            } else {
                envelope = 1
            }
            data[i] = Float(sin(twoPi * frequency * t) * envelope) * volume
        }

        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }
}

//
//  GymMembershipPreferences.swift
//  RockLog
//
//  Gym check-in code for the barcode pass.
//  Local UserDefaults + NSUbiquitousKeyValueStore so the pass survives
//  reinstall and follows the user’s iCloud account across devices.
//

import Foundation
import Observation

@Observable
final class GymMembershipStore {
    static let shared = GymMembershipStore()

    static let codeKey = "gymMembershipCode"
    static let labelKey = "gymMembershipLabel"
    static let formatKey = "gymMembershipFormat"

    var code: String = "" {
        didSet { persistIfNeeded(code, key: Self.codeKey, old: oldValue) }
    }
    var label: String = "" {
        didSet { persistIfNeeded(label, key: Self.labelKey, old: oldValue) }
    }
    var formatRaw: String = Format.code128.rawValue {
        didSet { persistIfNeeded(formatRaw, key: Self.formatKey, old: oldValue) }
    }

    private var isApplyingRemote = false
    private var kvsObserver: NSObjectProtocol?

    enum Format: String, CaseIterable, Identifiable {
        case code128 = "code128"
        case qr = "qr"

        var id: String { rawValue }

    }

    private init() {
        loadMerged()
        kvsObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: AppDefaults.cloud,
            queue: .main
        ) { [weak self] note in
            self?.applyExternalChange(note)
        }
        // Values arrive later via didChangeExternally — do not call synchronize()
        // here; it blocks the main thread on first launch.
    }

    deinit {
        if let kvsObserver {
            NotificationCenter.default.removeObserver(kvsObserver)
        }
    }

    /// Call on launch (and after iCloud becomes available) to pull remote values.
    func hydrateFromICloud() {
        loadMerged()
    }

    // MARK: - Load / save

    private func loadMerged() {
        isApplyingRemote = true
        defer { isApplyingRemote = false }

        let defaults = AppDefaults.local
        let kvs = AppDefaults.cloud

        // Prefer non-empty iCloud value so reinstall recovers the pass.
        code = firstNonEmpty(
            kvs.string(forKey: Self.codeKey),
            defaults.string(forKey: Self.codeKey)
        ) ?? ""
        label = firstNonEmpty(
            kvs.string(forKey: Self.labelKey),
            defaults.string(forKey: Self.labelKey)
        ) ?? ""
        let formatCandidate = firstNonEmpty(
            kvs.string(forKey: Self.formatKey),
            defaults.string(forKey: Self.formatKey)
        )
        formatRaw = Format(rawValue: formatCandidate ?? "")?.rawValue ?? Format.code128.rawValue

        // Push local-only values up so a phone that never synced still backs up.
        persistAll()
    }

    private func applyExternalChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reason = userInfo[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
        else {
            loadMerged()
            return
        }
        // Ignore account change wipe unless we want to clear — still reload.
        _ = reason
        if let keys = userInfo[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] {
            let ours: Set<String> = [Self.codeKey, Self.labelKey, Self.formatKey]
            guard keys.contains(where: { ours.contains($0) }) else { return }
        }
        loadMerged()
    }

    private func persistIfNeeded(_ value: String, key: String, old: String) {
        guard !isApplyingRemote, value != old else { return }
        AppDefaults.local.set(value, forKey: key)
        AppDefaults.cloud.set(value, forKey: key)
    }

    private func persistAll() {
        let defaults = AppDefaults.local
        let kvs = AppDefaults.cloud
        defaults.set(code, forKey: Self.codeKey)
        defaults.set(label, forKey: Self.labelKey)
        defaults.set(formatRaw, forKey: Self.formatKey)
        kvs.set(code, forKey: Self.codeKey)
        kvs.set(label, forKey: Self.labelKey)
        kvs.set(formatRaw, forKey: Self.formatKey)
    }

    private func firstNonEmpty(_ a: String?, _ b: String?) -> String? {
        let ta = a?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !ta.isEmpty { return a }
        let tb = b?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !tb.isEmpty { return b }
        return nil
    }
}

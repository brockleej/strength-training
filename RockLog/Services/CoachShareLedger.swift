//  Session IDs already sent to RockCoach. “Unsent workouts” is everything
//  completed that is not in this set.

import Foundation

enum CoachShareLedger {
    nonisolated static let idsKey = "coachSharedSessionIDs"
    /// History → Export “New since last export”. Kept apart from RockCoach sends.
    nonisolated static let historyIDsKey = "historyExportedSessionIDs"

    nonisolated static var sharedIDs: Set<UUID> { ids(forKey: idsKey) }

    nonisolated static func ids(forKey key: String) -> Set<UUID> {
        Set((AppDefaults.local.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    nonisolated static func markShared<S: Sequence>(_ ids: S, key: String = idsKey) where S.Element == UUID {
        let next = self.ids(forKey: key).union(ids)
        AppDefaults.local.set(next.map(\.uuidString).sorted(), forKey: key)
    }

    static func unshared(from sessions: [WorkoutSession], key: String = idsKey) -> [WorkoutSession] {
        unshared(from: sessions, alreadyShared: ids(forKey: key))
    }

    static func unshared(from sessions: [WorkoutSession], alreadyShared: Set<UUID>) -> [WorkoutSession] {
        sessions
            .filter { $0.isCompleted && !alreadyShared.contains($0.id) }
            .sorted { $0.date < $1.date }
    }
}

//  Nov 29 speed pass: the workout list and Focus keep their history numbers
//  between redraws. This counter tells them when those numbers may be stale:
//  it goes up on every save that changes anything except the open workout
//  (a finished or edited past session, a weigh-in, machine steps, a gym).
//  Logging a set in the open workout does not move it.

import Foundation
import SwiftData
import Observation

@MainActor
@Observable
final class HistoryRevision {
    private(set) var value = 0
    @ObservationIgnored private weak var context: ModelContext?
    @ObservationIgnored private var observer: NSObjectProtocol?

    private static var shared: [ObjectIdentifier: HistoryRevision] = [:]

    /// One counter per context, made on first use.
    static func of(_ context: ModelContext) -> HistoryRevision {
        let id = ObjectIdentifier(context)
        if let existing = shared[id], existing.context === context { return existing }
        shared = shared.filter { $0.value.context != nil }
        let made = HistoryRevision(context: context)
        shared[id] = made
        return made
    }

    private init(context: ModelContext) {
        self.context = context
        observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave,
            object: context,
            queue: nil
        ) { [weak self] note in
            // The main context saves on main; anything else catches up there.
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.saw(note) }
            } else {
                DispatchQueue.main.async { self?.value += 1 }
            }
        }
    }

    private func saw(_ note: Notification) {
        guard let context else { return }
        if Self.changesHistory(userInfo: note.userInfo, in: context) { value += 1 }
    }

    /// False only when every inserted or updated row is part of an unfinished
    /// workout and nothing was deleted. Anything unknown counts as a change.
    static func changesHistory(userInfo: [AnyHashable: Any]?, in context: ModelContext) -> Bool {
        guard let userInfo else { return true }
        if userInfo[ModelContext.NotificationKey.invalidatedAllIdentifiers.rawValue] != nil { return true }
        let deleted = userInfo[ModelContext.NotificationKey.deletedIdentifiers.rawValue] as? [PersistentIdentifier] ?? []
        guard deleted.isEmpty else { return true }
        let inserted = userInfo[ModelContext.NotificationKey.insertedIdentifiers.rawValue] as? [PersistentIdentifier] ?? []
        let updated = userInfo[ModelContext.NotificationKey.updatedIdentifiers.rawValue] as? [PersistentIdentifier] ?? []
        // Logging a lift's first set today adds a record, which also marks the
        // lift itself as updated (its records list). That alone is not history.
        let liftsGainingTodayRecord = Set(inserted.compactMap { id -> PersistentIdentifier? in
            guard id.entityName == String(describing: ExerciseRecord.self),
                  let record: ExerciseRecord = context.registeredModel(for: id),
                  isOpen(record.session) else { return nil }
            return record.exercise?.persistentModelID
        })
        for id in inserted + updated where !isOpenWorkoutRow(id, in: context) {
            if liftsGainingTodayRecord.contains(id) { continue }
            return true
        }
        return false
    }

    private static func isOpenWorkoutRow(_ id: PersistentIdentifier, in context: ModelContext) -> Bool {
        // registeredModel(for:) traps on a type mismatch, so pick the type by entity name.
        switch id.entityName {
        case String(describing: SetRecord.self):
            let set: SetRecord? = context.registeredModel(for: id)
            return isOpen(set?.exerciseRecord?.session)
        case String(describing: ExerciseRecord.self):
            let record: ExerciseRecord? = context.registeredModel(for: id)
            return isOpen(record?.session)
        case String(describing: WorkoutSession.self):
            let session: WorkoutSession? = context.registeredModel(for: id)
            return isOpen(session)
        default:
            return false
        }
    }

    private static func isOpen(_ session: WorkoutSession?) -> Bool {
        guard let session else { return false }
        return !session.isCompleted
    }
}

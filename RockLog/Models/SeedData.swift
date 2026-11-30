import Foundation
import os
import SwiftData

struct SeedData {
    /// One-time, idempotent display-name corrections for seeded exercises.
    /// Runs on every launch and after every backup restore — existing records
    /// keep their relationships (rename only), and restoring an old backup
    /// re-applies the fix on the spot.
    static func migrateExerciseNames(context: ModelContext, saves: Bool = true) {
        let renames = [
            "Hip Abduction (Inner)": "Hip Adduction (Inner)",
            "Rear Deltoid": "Rear Delt Fly",
            "Pulldown": "Lat Pulldown",
            "Row": "Seated Cable Row",
            "Glute": "Glute Bridge",
            "Calf Extension": "Standing Calf Raise",
            "Abdominal": "Cable Crunch",
            "Leg Curl": "Lying Hamstring Curl",
            "Seated Leg Curl": "Seated Hamstring Curl",
        ]
        let descriptor = FetchDescriptor<Exercise>()
        guard let all = try? context.fetch(descriptor) else { return }
        var changed = false
        for exercise in all {
            if let newName = renames[exercise.name] {
                // Only rename if the target name isn't already taken (avoid merge clashes).
                let targetExists = all.contains { $0.id != exercise.id && $0.name == newName }
                if !targetExists {
                    exercise.name = newName
                    changed = true
                }
            }
        }
        if changed, saves { ModelSave.logged(context, action: "SeedData") }
    }

    /// Upgrade stock compound lifts to multi-muscle labels (idempotent).
    /// Custom exercises are left alone. Only replaces when the stored muscle is a
    /// single legacy primary that matches the old catalog single-group tag.
    static func migrateCompoundMuscleGroups(context: ModelContext) {
        let byName = Dictionary(
            exerciseCatalog.map { ($0.name.lowercased(), $0.muscle) },
            uniquingKeysWith: { first, _ in first }
        )
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var changed = false
        for exercise in all {
            guard !exercise.isCustom else { continue }
            guard let catalogMuscle = byName[exercise.name.lowercased()] else { continue }
            // Skip if already multi-tagged the same way.
            let current = exercise.muscleGroupNames.map { $0.lowercased() }.sorted()
            let target = catalogMuscle
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty }
                .sorted()
            guard current != target else { continue }
            // Don't overwrite user-edited multi-muscle that diverged from catalog
            // unless still single-muscle (typical stock seed).
            if exercise.muscleGroupNames.count > 1, current != target {
                // Only upgrade when catalog is a strict expansion of the primary.
                guard let primary = exercise.muscleGroupNames.first?.lowercased(),
                      target.contains(primary),
                      target.count > current.count
                else { continue }
            }
            exercise.muscleGroup = catalogMuscle
            changed = true
        }
        if changed { ModelSave.logged(context, action: "SeedData") }
    }

    /// Removes duplicate exercises (same name), keeping the one with the most history.
    /// Grouping by name only — not name+days — so a seeded starter and the user's
    /// copy of the same lift collapse instead of both showing on the day.
    /// Safe to re-run after CloudKit import (second device can seed before iCloud lands).
    static func deduplicateExercises(context: ModelContext) {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var grouped: [String: [Exercise]] = [:]
        for exercise in exercises {
            let key = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            grouped[key, default: []].append(exercise)
        }
        let snapshotIDs = Set((loadDayPlanSnapshot() ?? []).flatMap(\.exerciseIDs))
        for (_, group) in grouped where group.count > 1 {
            let sorted = group.sorted { lhs, rhs in
                let lhsSnap = snapshotIDs.contains(lhs.id)
                let rhsSnap = snapshotIDs.contains(rhs.id)
                if lhsSnap != rhsSnap { return lhsSnap && !rhsSnap }
                if lhs.recordsArray.count != rhs.recordsArray.count {
                    return lhs.recordsArray.count > rhs.recordsArray.count
                }
                return lhs.dayTypeNames.count < rhs.dayTypeNames.count
            }
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                for record in duplicate.recordsArray {
                    record.exercise = keeper
                }
                context.delete(duplicate)
            }
        }
        ModelSave.logged(context, action: "SeedData")
    }

    /// Collapses duplicate split days (same name, case-insensitive) that can appear when
    /// a fresh install seeds before CloudKit imports an existing split from iCloud.
    static func deduplicateSplitDays(context: ModelContext, reloadCatalog: Bool = true) {
        let days = (try? context.fetch(FetchDescriptor<SplitDay>())) ?? []
        var grouped: [String: [SplitDay]] = [:]
        for day in days {
            let key = day.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            grouped[key, default: []].append(day)
        }
        var changed = false
        for (_, group) in grouped where group.count > 1 {
            // Prefer the row with the lowest sortOrder (canonical catalog order), then stable id.
            let sorted = group.sorted {
                if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
                return $0.id.uuidString < $1.id.uuidString
            }
            for duplicate in sorted.dropFirst() {
                context.delete(duplicate)
                changed = true
            }
        }
        if changed {
            ModelSave.logged(context, action: "SeedData")
            // reload() calls this with reloadCatalog: false to avoid recursion.
            if reloadCatalog {
                DayTypeRegistry.shared.reload(context: context)
            }
        }
    }

    /// Post-import hygiene after CloudKit merges remote rows with a local seed.
    static func reconcileAfterCloudKitImport(context: ModelContext) {
        // A merge can deliver two exercise rows that still share the schema-default id.
        reassignDuplicateExerciseIDs(context: context, persistSnapshot: true)
        migrateExerciseNames(context: context)
        migrateCompoundMuscleGroups(context: context)
        deduplicateExercises(context: context)
        deduplicateSplitDays(context: context)
        reconcileSplitToSnapshot(context: context)
        stripUnusedStarterExtrasIfNeeded(context: context)
        reconcileDayPlansToSnapshot(context: context)
        persistSplitSnapshotIfAuthoritative(context: context)
    }

    /// UserDefaults: once the user applies a preset or edits days, never re-seed
    /// a default split over an empty store (wait for CloudKit instead).
    static let hasConfiguredSplitKey = "hasConfiguredSplit"
    static let preferredSplitPresetKey = "preferredSplitPresetRaw"
    /// JSON array of `SplitDayBackup` — membership + order + styling.
    static let splitSnapshotKey = "configuredSplitDaysJSON"
    /// JSON array of `DayPlanBackup` — which lifts sit on each day, in order.
    static let dayPlanSnapshotKey = "configuredDayPlansJSON"
    static let hasSeededExercisesKey = "hasSeededExercises"
    static let strippedUnusedStarterExtrasKey = "strippedUnusedStarterExtrasV1"

    static func markSplitConfigured(preset: SplitPreset? = nil, context: ModelContext? = nil) {
        AppDefaults.local.set(true, forKey: hasConfiguredSplitKey)
        if mirrorsSplitToICloud {
            let kvs = AppDefaults.cloud
            kvs.set(true, forKey: hasConfiguredSplitKey)
            if let preset {
                kvs.set(preset.rawValue, forKey: preferredSplitPresetKey)
            }
        }
        if let preset {
            AppDefaults.local.set(preset.rawValue, forKey: preferredSplitPresetKey)
        }
        if let context {
            persistSplitSnapshot(context: context)
        }
    }

    /// UI tests run against synthetic data. Publishing that split into the
    /// signed-in tester's iCloud account would overwrite a real plan.
    private static var mirrorsSplitToICloud: Bool {
        #if DEBUG
        !UITestLaunch.isEnabled
        #else
        true
        #endif
    }

    /// Pull split prefs from iCloud KVS into local UserDefaults (call on launch).
    static func hydrateSplitPreferencesFromICloud() {
        let kvs = AppDefaults.cloud
        if kvs.bool(forKey: hasConfiguredSplitKey) {
            AppDefaults.local.set(true, forKey: hasConfiguredSplitKey)
        }
        if let raw = kvs.string(forKey: preferredSplitPresetKey), !raw.isEmpty {
            AppDefaults.local.set(raw, forKey: preferredSplitPresetKey)
        }
        if let json = kvs.string(forKey: splitSnapshotKey), !json.isEmpty {
            AppDefaults.local.set(json, forKey: splitSnapshotKey)
        }
        if let json = kvs.string(forKey: dayPlanSnapshotKey), !json.isEmpty {
            AppDefaults.local.set(json, forKey: dayPlanSnapshotKey)
        }
    }

    static func loadSplitSnapshot() -> [SplitDayBackup]? {
        let json = AppDefaults.local.string(forKey: splitSnapshotKey)
            ?? (mirrorsSplitToICloud
                ? AppDefaults.cloud.string(forKey: splitSnapshotKey)
                : nil)
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([SplitDayBackup].self, from: data)
    }

    /// Write the live Today split (days + order) to UserDefaults and iCloud KVS.
    static func persistSplitSnapshot(context: ModelContext) {
        let rows = fetchSplitDays(context: context)
        guard !rows.isEmpty else { return }
        let snaps = rows.enumerated().map { index, row in
            SplitDayBackup(
                id: row.id,
                name: row.name,
                systemImage: row.systemImage,
                subtitle: row.subtitle,
                colorHex: row.colorHex,
                includesAllExercises: row.includesAllExercises,
                sortOrder: index
            )
        }
        guard let data = try? JSONEncoder().encode(snaps),
              let json = String(data: data, encoding: .utf8)
        else { return }
        AppDefaults.local.set(json, forKey: splitSnapshotKey)
        AppDefaults.local.set(true, forKey: hasConfiguredSplitKey)
        if mirrorsSplitToICloud {
            let kvs = AppDefaults.cloud
            kvs.set(json, forKey: splitSnapshotKey)
            kvs.set(true, forKey: hasConfiguredSplitKey)
        }
        persistDayPlanSnapshot(context: context)
    }

    /// Avoid publishing a local bro-split + real-split union over a good remote snapshot.
    static func persistSplitSnapshotIfAuthoritative(context: ModelContext) {
        let rows = fetchSplitDays(context: context)
        guard !rows.isEmpty else { return }
        if let remote = loadSplitSnapshot(), !remote.isEmpty {
            let localNames = Set(rows.map { $0.name.lowercased() })
            let remoteNames = Set(remote.map { $0.name.lowercased() })
            if remoteNames.isSubset(of: localNames), remoteNames != localNames {
                let extras = localNames.subtracting(remoteNames)
                if extras.isSubset(of: broSplitNameSet) { return }
            }
        }
        persistSplitSnapshot(context: context)
    }

    /// Write the live per-day rosters to UserDefaults and iCloud KVS.
    /// Skip when every day is empty — that is the reinstall window before
    /// CloudKit brings the user's lifts, not a real "cleared all days" plan.
    static func persistDayPlanSnapshot(context: ModelContext) {
        let plans = captureDayPlans(context: context)
        guard plans.contains(where: { !$0.exerciseIDs.isEmpty }) else { return }
        storeDayPlanSnapshot(plans)
    }

    /// Persist after the user adds/removes a lift from a day.
    static func persistUserPlan(context: ModelContext) {
        persistSplitSnapshot(context: context)
    }

    static func loadDayPlanSnapshot() -> [DayPlanBackup]? {
        let json = AppDefaults.local.string(forKey: dayPlanSnapshotKey)
            ?? (mirrorsSplitToICloud
                ? AppDefaults.cloud.string(forKey: dayPlanSnapshotKey)
                : nil)
        guard let json, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([DayPlanBackup].self, from: data)
    }

    static func storeDayPlanSnapshot(_ plans: [DayPlanBackup]) {
        guard let data = try? JSONEncoder().encode(plans),
              let json = String(data: data, encoding: .utf8)
        else { return }
        AppDefaults.local.set(json, forKey: dayPlanSnapshotKey)
        if mirrorsSplitToICloud {
            AppDefaults.cloud.set(json, forKey: dayPlanSnapshotKey)
        }
    }

    static func captureDayPlans(context: ModelContext) -> [DayPlanBackup] {
        let splitDays = fetchSplitDays(context: context)
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        return captureDayPlans(from: exercises, splitDays: splitDays)
    }

    static func captureDayPlans(from exercises: [Exercise], splitDays: [SplitDay]) -> [DayPlanBackup] {
        splitDays.compactMap { row in
            guard !row.includesAllExercises else { return nil }
            let day = DayType(rawValue: row.name)
            let members = exercises
                .filter { $0.belongs(to: day) }
                .sorted {
                    let lhs = $0.sortIndex(for: day)
                    let rhs = $1.sortIndex(for: day)
                    if lhs != rhs { return lhs < rhs }
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
            return DayPlanBackup(dayName: row.name, exerciseIDs: members.map(\.id))
        }
    }

    /// Restore a backup's day rosters (or derive them from restored exercises).
    /// - Parameter saves: When false, only mutates SwiftData rows. The caller
    ///   saves once and writes the UserDefaults mirror after that save commits.
    static func restoreDayPlans(from backup: AppBackup, context: ModelContext, saves: Bool = true) {
        if let plans = backup.dayPlans, !plans.isEmpty {
            if saves {
                storeDayPlanSnapshot(plans)
            }
            // applyDayPlanSnapshot repairs duplicate exercise ids, then pins membership.
            _ = applyDayPlanSnapshot(plans, context: context, saves: saves)
            return
        }
        // No roster in the file. Repair ids already stored from the schema-default
        // bug before a rebuilt snapshot is captured.
        reassignDuplicateExerciseIDs(context: context, persistSnapshot: saves)
        if saves {
            persistDayPlanSnapshot(context: context)
        }
    }

    private static let dayPlanLog = Logger(subsystem: "com.lee.lift2026", category: "DayPlan")

    /// The row that sorts first for an id keeps it. Each later row gets a new
    /// id. `Exercise` has no creation date, so the order is `sortOrder`, then
    /// name, then `persistentModelID`. Logs move onto the kept row before the
    /// id change so the cascade on `records` cannot drop them. Other
    /// UUID-keyed references are copied onto the new id. Existing stores can
    /// already contain these duplicates, so this logs and repairs.
    @discardableResult
    static func reassignDuplicateExerciseIDs(
        context: ModelContext,
        persistSnapshot: Bool
    ) -> [UUID: [UUID]] {
        let fetched = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        // Copy the sort fields first. `sorted(by:)` calls its predicate in a
        // nonisolated context; reading the models there was the main-actor
        // warning at this line, and a mutating read during the sort traps
        // as Crash: RockLog. The predicate below closes over these lets only.
        let keys: [(index: Int, sortOrder: Int, name: String, persistentID: String)] =
            fetched.enumerated().map { offset, exercise in
                let sortOrder = exercise.sortOrder
                let name = exercise.name
                let persistentID = String(describing: exercise.persistentModelID)
                return (offset, sortOrder, name, persistentID)
            }
        // A let. The predicate does not close over a var, and it does not
        // read the exercise rows while `sorted` is running.
        let keepBefore: (
            (index: Int, sortOrder: Int, name: String, persistentID: String),
            (index: Int, sortOrder: Int, name: String, persistentID: String)
        ) -> Bool = { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.persistentID < rhs.persistentID
        }
        let ranked = keys.sorted(by: keepBefore)
        let ordered = ranked.map { fetched[$0.index] }
        var seen = Set<UUID>()
        var keepers: [UUID: Exercise] = [:]
        var repairs: [UUID: [UUID]] = [:]
        var pending: [(exercise: Exercise, fresh: UUID, old: UUID)] = []
        for exercise in ordered {
            let old = exercise.id
            if seen.insert(old).inserted {
                keepers[old] = exercise
            } else {
                let fresh = UUID()
                pending.append((exercise, fresh, old))
                repairs[old, default: []].append(fresh)
            }
        }
        guard !pending.isEmpty else { return [:] }

        // Do not read `exercise.records` here. Faulting that to-many while two
        // rows still share an id traps SwiftData (Crash: RockLog). Fetch logs
        // and point them at the kept row before the duplicate's id changes.
        let records = (try? context.fetch(FetchDescriptor<ExerciseRecord>())) ?? []
        for item in pending {
            let attached = records.filter { record in
                guard let owner = record.exercise else { return false }
                return owner === item.exercise
            }
            if let keeper = keepers[item.old] {
                for record in attached {
                    record.exercise = keeper
                }
            }
            item.exercise.id = item.fresh
            copyExerciseReferences(from: item.old, to: item.fresh, context: context)
        }

        if persistSnapshot, let stored = loadDayPlanSnapshot(), !stored.isEmpty {
            storeDayPlanSnapshot(expandDayPlans(stored, repairs: repairs))
        }
        let sample = pending[0].old.uuidString
        dayPlanLog.error(
            "Reassigned \(pending.count, privacy: .public) duplicate exercise id(s); sample \(sample, privacy: .public)"
        )
        return repairs
    }

    private static func copyExerciseReferences(from old: UUID, to fresh: UUID, context: ModelContext) {
        let sessions = (try? context.fetch(FetchDescriptor<WorkoutSession>())) ?? []
        for session in sessions where session.suppressedExerciseIDs.contains(old) {
            session.suppressExercise(id: fresh)
        }
        if context.container.schema.entities.contains(where: { $0.name == "MachineStackProfile" }) {
            let profiles = (try? context.fetch(FetchDescriptor<MachineStackProfile>())) ?? []
            for profile in profiles where profile.exerciseID == old {
                let copy = MachineStackProfile(gymID: profile.gymID, exerciseID: fresh)
                ExplicitPersistentID.pin(UUID(), assign: { copy.id = $0 }) {
                    context.insert(copy)
                }
                copy.gymID = profile.gymID
                copy.exerciseID = fresh
                copy.definition = profile.definition
                copy.updatedAt = profile.updatedAt
            }
        }
        RestTimerPreferences.copyExerciseSetting(from: old, to: fresh)
    }

    static func expandDayPlans(_ plans: [DayPlanBackup], repairs: [UUID: [UUID]]) -> [DayPlanBackup] {
        guard !repairs.isEmpty else { return plans }
        return plans.map { plan in
            var ids: [UUID] = []
            var seen = Set<UUID>()
            for id in plan.exerciseIDs {
                if seen.insert(id).inserted {
                    ids.append(id)
                }
                for fresh in repairs[id] ?? [] {
                    if seen.insert(fresh).inserted {
                        ids.append(fresh)
                    }
                }
            }
            return DayPlanBackup(dayName: plan.dayName, exerciseIDs: ids)
        }
    }

    /// Pin each snapshot day's roster to those IDs. Extra lifts (re-seeded starters
    /// that CloudKit re-imported) are removed from snapshot days only.
    /// - Parameter replaceAllMembership: When true, lifts not in the snapshot
    ///   become unassigned (library only). Used when a planned block replaces
    ///   the whole split — not a backup restore.
    @discardableResult
    static func applyDayPlanSnapshot(
        _ snapshot: [DayPlanBackup],
        context: ModelContext,
        replaceAllMembership: Bool = false,
        saves: Bool = true
    ) -> Bool {
        guard !snapshot.isEmpty else { return false }
        let repairs = reassignDuplicateExerciseIDs(context: context, persistSnapshot: saves)
        let roster = expandDayPlans(snapshot, repairs: repairs)
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        guard !exercises.isEmpty else {
            return !repairs.isEmpty
        }
        // Ids are unique after the repair above. A leftover collision still
        // keeps the first row and does not trap.
        var byID: [UUID: Exercise] = [:]
        byID.reserveCapacity(exercises.count)
        for exercise in exercises where byID[exercise.id] == nil {
            byID[exercise.id] = exercise
        }
        let snapshotDays = Set(roster.map { $0.dayName.lowercased() })

        var intended: [UUID: [DayType]] = [:]
        for plan in roster {
            let day = DayType(rawValue: plan.dayName)
            for (index, id) in plan.exerciseIDs.enumerated() {
                intended[id, default: []].append(day)
                byID[id]?.setSortIndex(index, for: day)
            }
        }

        var changed = !repairs.isEmpty
        for exercise in exercises {
            let current = exercise.days
            let keepOutsideSnapshot = replaceAllMembership
                ? []
                : current.filter {
                    !snapshotDays.contains($0.rawValue.lowercased())
                }
            let snapshotMembership = intended[exercise.id] ?? []
            let next = snapshotMembership + keepOutsideSnapshot
            let currentNames = Set(current.map { $0.rawValue.lowercased() })
            let nextNames = Set(next.map { $0.rawValue.lowercased() })
            if currentNames != nextNames {
                exercise.setDayTypes(next)
                changed = true
            }
        }
        if changed, saves {
            ModelSave.logged(context, action: "SeedData")
        }
        return changed
    }

    @discardableResult
    static func reconcileDayPlansToSnapshot(context: ModelContext) -> Bool {
        guard let snapshot = loadDayPlanSnapshot(), !snapshot.isEmpty else { return false }
        return applyDayPlanSnapshot(snapshot, context: context)
    }

    /// Replace the local day list so it matches the saved snapshot (names + order).
    @discardableResult
    static func reconcileSplitToSnapshot(context: ModelContext) -> Bool {
        if let snapshot = loadSplitSnapshot(), !snapshot.isEmpty {
            return applySplitSnapshot(snapshot, context: context)
        }
        return stripSeedExtrasUsingPreset(context: context)
    }

    static func applySplitSnapshot(
        _ snapshot: [SplitDayBackup],
        context: ModelContext,
        saves: Bool = true
    ) -> Bool {
        let desired = snapshot.sorted { $0.sortOrder < $1.sortOrder }
        guard !desired.isEmpty else { return false }
        let existing = fetchSplitDays(context: context)
        var byName: [String: SplitDay] = [:]
        for row in existing {
            byName[row.name.lowercased()] = row
        }
        let wanted = Set(desired.map { $0.name.lowercased() })
        var changed = false

        for extra in existing where !wanted.contains(extra.name.lowercased()) {
            context.delete(extra)
            changed = true
        }

        for (index, snap) in desired.enumerated() {
            let key = snap.name.lowercased()
            if let row = byName[key] {
                if row.sortOrder != index
                    || row.systemImage != snap.systemImage
                    || row.subtitle != snap.subtitle
                    || row.colorHex != snap.colorHex
                    || row.includesAllExercises != snap.includesAllExercises
                    || row.name != snap.name
                {
                    row.name = snap.name
                    row.systemImage = snap.systemImage
                    row.subtitle = snap.subtitle
                    row.colorHex = snap.colorHex
                    row.includesAllExercises = snap.includesAllExercises
                    row.sortOrder = index
                    changed = true
                }
            } else {
                let day = SplitDay(
                    name: snap.name,
                    systemImage: snap.systemImage,
                    subtitle: snap.subtitle,
                    colorHex: UInt32(truncatingIfNeeded: snap.colorHex),
                    includesAllExercises: snap.includesAllExercises,
                    sortOrder: index
                )
                ExplicitPersistentID.pin(snap.id, assign: { day.id = $0 }) {
                    context.insert(day)
                }
                changed = true
            }
        }

        if changed, saves {
            ModelSave.logged(context, action: "SeedData")
        }
        return changed
    }

    /// When KVS only knows the last preset, drop leftover bro-split days (Arms / Full Body)
    /// that CloudKit re-imported after a first-run seed.
    static func stripSeedExtrasUsingPreset(context: ModelContext) -> Bool {
        let raw = AppDefaults.local.string(forKey: preferredSplitPresetKey) ?? ""
        guard let preset = SplitPreset(rawValue: raw), preset != .broSplit else { return false }
        let allowed = Set(preset.definitions.map { $0.name.lowercased() })
        let rows = fetchSplitDays(context: context)
        let names = Set(rows.map { $0.name.lowercased() })
        guard allowed.isSubset(of: names) else { return false }
        let extras = rows.filter { row in
            let key = row.name.lowercased()
            return !allowed.contains(key) && broSplitNameSet.contains(key)
        }
        guard !extras.isEmpty else { return false }
        extras.forEach { context.delete($0) }
        let remaining = fetchSplitDays(context: context)
        for (index, row) in remaining.enumerated() {
            row.sortOrder = index
        }
        ModelSave.logged(context, action: "SeedData")
        persistSplitSnapshot(context: context)
        return true
    }

    /// Seeds day types only when the store is empty. Prefer the saved snapshot,
    /// then the last preset — never bro-split over a configured iCloud split.
    static func seedSplitDaysIfNeeded(context: ModelContext, saves: Bool = true) {
        let count = (try? context.fetchCount(FetchDescriptor<SplitDay>())) ?? 0
        guard count == 0 else { return }

        if let snapshot = loadSplitSnapshot(), !snapshot.isEmpty {
            _ = applySplitSnapshot(snapshot, context: context, saves: saves)
            return
        }

        if AppDefaults.local.bool(forKey: hasConfiguredSplitKey) {
            let raw = AppDefaults.local.string(forKey: preferredSplitPresetKey) ?? ""
            if let preset = SplitPreset(rawValue: raw) {
                insertPresetDays(preset, context: context, saves: saves)
            }
            return
        }

        // Brand-new install: wait for the first-use picker. Do not invent Bro Split.
    }

    /// True when this phone has never chosen a split (first use, no iCloud snapshot).
    static func needsFirstUseSplitSetup(context: ModelContext) -> Bool {
        if AppDefaults.local.bool(forKey: hasConfiguredSplitKey) { return false }
        if loadSplitSnapshot() != nil { return false }
        if loadDayPlanSnapshot() != nil { return false }
        let splitCount = (try? context.fetchCount(FetchDescriptor<SplitDay>())) ?? 0
        return splitCount == 0
    }

    private static let broSplitNameSet: Set<String> = ["arms", "legs", "full body"]

    private static func fetchSplitDays(context: ModelContext) -> [SplitDay] {
        (try? context.fetch(
            FetchDescriptor<SplitDay>(sortBy: [
                SortDescriptor(\SplitDay.sortOrder),
                SortDescriptor(\SplitDay.name),
            ])
        )) ?? []
    }

    private static func insertPresetDays(_ preset: SplitPreset, context: ModelContext, saves: Bool = true) {
        for (index, def) in preset.definitions.enumerated() {
            let day = SplitDay(definition: def)
            day.sortOrder = index
            context.insert(day)
        }
        if saves {
            ModelSave.logged(context, action: "SeedData")
        }
    }

    /// Upgrade stock day icons when the user still has the old defaults
    /// (does not overwrite a custom pick).
    static func migrateDayTypeIcons(context: ModelContext) {
        let upgrades: [String: (legacy: Set<String>, preferred: String)] = [
            "Push": (["figure.strengthtraining.traditional"], "dumbbell.fill"),
            "Pull": (["figure.climbing"], "figure.indoor.rowing"),
            "Legs": (["figure.walk"], "figure.stair.stepper"),
            "Posterior Chain": (
                ["figure.strengthtraining.functional", "figure.walk"],
                "figure.strengthtraining.functional"
            ),
            "Full Body": (
                ["figure.strengthtraining.functional", "figure.arms.open"],
                "figure.cross.training"
            ),
            "Arms": (["figure.arms.open"], "figure.arms.open"),
            "Upper": (["figure.arms.open"], "figure.strengthtraining.traditional"),
            "Lower": (["figure.walk"], "figure.stair.stepper"),
        ]

        let rows = (try? context.fetch(FetchDescriptor<SplitDay>())) ?? []
        var changed = false
        for row in rows {
            guard let upgrade = upgrades[row.name] else { continue }
            if upgrade.legacy.contains(row.systemImage), row.systemImage != upgrade.preferred {
                row.systemImage = upgrade.preferred
                changed = true
            }
        }
        if changed { ModelSave.logged(context, action: "SeedData") }
        migrateClashingDayColors(context: context)
    }

    /// Pull used the same blue as Lower/Legs. Only rewrite that stock clash.
    static func migrateClashingDayColors(context: ModelContext) {
        let lowerBlue = Int(0x3F9CFF)
        let pullPurple = Int(0xB569FF)
        let rows = (try? context.fetch(FetchDescriptor<SplitDay>())) ?? []
        var changed = false
        for row in rows where row.name == "Pull" && row.colorHex == lowerBlue {
            row.colorHex = pullPurple
            changed = true
        }
        if changed { ModelSave.logged(context, action: "SeedData") }
    }

    // MARK: - Exercise catalog

    /// (name, muscle group(s), default home day).
    /// `muscle` may be comma-separated for compounds: `"Chest, Triceps, Shoulders"`.
    /// Primary muscle is listed first (charts / section buckets use the primary).
    /// Home day is a starting tag only — users reassign freely.
    static let exerciseCatalog: [(name: String, muscle: String, day: DayType)] = {
        var items: [(String, String, DayType)] = []

        // MARK: Chest (Push)
        items += [
            ("Barbell Bench Press", "Chest, Triceps, Shoulders", .push),
            ("Incline Barbell Bench Press", "Chest, Triceps, Shoulders", .push),
            ("Decline Barbell Bench Press", "Chest, Triceps", .push),
            ("Dumbbell Bench Press", "Chest, Triceps, Shoulders", .push),
            ("Incline Dumbbell Press", "Chest, Triceps, Shoulders", .push),
            ("Decline Dumbbell Press", "Chest, Triceps", .push),
            ("Chest Press", "Chest, Triceps", .push),
            ("Machine Chest Press", "Chest, Triceps", .push),
            ("Pectoral Fly", "Chest", .push),
            ("Cable Fly", "Chest", .push),
            ("Pec Deck", "Chest", .push),
            ("Push-Up", "Chest, Triceps, Shoulders", .push),
            ("Dip (Chest)", "Chest, Triceps, Shoulders", .push),
        ]

        // MARK: Shoulders (Push)
        items += [
            ("Overhead Press", "Shoulders, Triceps", .push),
            ("Shoulder Press", "Shoulders, Triceps", .push),
            ("Seated Dumbbell Shoulder Press", "Shoulders, Triceps", .push),
            ("Arnold Press", "Shoulders, Triceps", .push),
            ("Lateral Raise", "Shoulders", .push),
            ("Cable Lateral Raise", "Shoulders", .push),
            ("Front Raise", "Shoulders", .push),
            ("Upright Row", "Shoulders, Traps", .push),
            ("Machine Shoulder Press", "Shoulders, Triceps", .push),
        ]

        // MARK: Triceps (Push)
        items += [
            ("Triceps Press", "Triceps", .push),
            ("Triceps Pushdown", "Triceps", .push),
            ("Overhead Triceps Extension", "Triceps", .push),
            ("Skull Crusher", "Triceps", .push),
            ("Close-Grip Bench Press", "Triceps, Chest", .push),
            ("Dip (Triceps)", "Triceps, Chest", .push),
            ("Kickback", "Triceps", .push),
        ]

        // MARK: Back — vertical / horizontal pull (Pull)
        items += [
            ("Pull-Up", "Back, Biceps", .pull),
            ("Chin-Up", "Back, Biceps", .pull),
            ("Lat Pulldown", "Back, Biceps", .pull),
            ("Wide-Grip Lat Pulldown", "Back, Biceps", .pull),
            ("Neutral-Grip Lat Pulldown", "Back, Biceps", .pull),
            ("Straight-Arm Pulldown", "Back", .pull),
            ("Seated Cable Row", "Back, Biceps", .pull),
            ("Chest-Supported Row", "Back, Biceps", .pull),
            ("Chest-Supported T-Bar Row", "Back, Biceps", .pull),
            ("Barbell Bent-Over Row", "Back, Biceps, Lower Back", .pull),
            ("Pendlay Row", "Back, Biceps, Lower Back", .pull),
            ("One-Arm Dumbbell Row", "Back, Biceps", .pull),
            ("Meadows Row", "Back, Biceps", .pull),
            ("Machine Row", "Back, Biceps", .pull),
            ("Inverted Row", "Back, Biceps", .pull),
            ("Face Pull", "Rear Delts, Traps", .pull),
            ("Rear Delt Fly", "Rear Delts", .pull),
            ("Reverse Pec Deck", "Rear Delts", .pull),
            ("Band Pull-Apart", "Rear Delts", .pull),
        ]

        // MARK: Biceps (Pull)
        items += [
            ("Biceps Curl", "Biceps", .pull),
            ("Barbell Curl", "Biceps", .pull),
            ("Dumbbell Curl", "Biceps", .pull),
            ("Hammer Curl", "Biceps", .pull),
            ("Incline Dumbbell Curl", "Biceps", .pull),
            ("Preacher Curl", "Biceps", .pull),
            ("Cable Curl", "Biceps", .pull),
            ("Concentration Curl", "Biceps", .pull),
        ]

        // MARK: Quads / knee-dominant (Legs)
        items += [
            ("Barbell Back Squat", "Quads, Glutes, Lower Back", .legs),
            ("Front Squat", "Quads, Glutes, Core", .legs),
            ("Smith Machine Squat", "Quads, Glutes", .legs),
            ("Hack Squat", "Quads, Glutes", .legs),
            ("Pendulum Squat", "Quads, Glutes", .legs),
            ("Safety Bar Squat", "Quads, Glutes, Lower Back", .legs),
            ("Goblet Squat", "Quads, Glutes, Core", .legs),
            ("Leg Press", "Quads, Glutes", .legs),
            ("Seated Leg Press", "Quads, Glutes", .legs),
            ("Leg Extension", "Quads", .legs),
            ("Poliquin Step-Up", "Quads, Glutes", .legs),
            ("Bulgarian Split Squat", "Quads, Glutes", .legs),
            ("Walking Lunge", "Quads, Glutes", .legs),
            ("Reverse Lunge", "Quads, Glutes", .legs),
            ("Sissy Squat", "Quads", .legs),
            ("Belt Squat", "Quads, Glutes", .legs),
        ]

        // MARK: Hamstrings / posterior (Posterior Chain)
        items += [
            ("Conventional Deadlift", "Hamstrings, Glutes, Lower Back, Back", .posteriorChain),
            ("Sumo Deadlift", "Hamstrings, Glutes, Quads, Lower Back", .posteriorChain),
            ("Romanian Deadlift", "Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Stiff-Leg Deadlift", "Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Trap Bar Deadlift", "Quads, Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Single-Leg Romanian Deadlift", "Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Lying Hamstring Curl", "Hamstrings", .posteriorChain),
            ("Seated Hamstring Curl", "Hamstrings", .posteriorChain),
            ("Standing Hamstring Curl", "Hamstrings", .posteriorChain),
            ("Nordic Hamstring Curl", "Hamstrings", .posteriorChain),
            ("Seated Good Morning", "Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Standing Good Morning", "Hamstrings, Glutes, Lower Back", .posteriorChain),
            ("Back Extension", "Lower Back, Glutes, Hamstrings", .posteriorChain),
            ("45° Back Extension", "Lower Back, Glutes, Hamstrings", .posteriorChain),
            ("Reverse Hyper", "Glutes, Hamstrings, Lower Back", .posteriorChain),
            ("QL Extension", "Lower Back", .posteriorChain),
            ("Cable Pull-Through", "Glutes, Hamstrings", .posteriorChain),
            ("Hip Thrust", "Glutes, Hamstrings", .posteriorChain),
            ("Barbell Hip Thrust", "Glutes, Hamstrings", .posteriorChain),
            ("Glute Bridge", "Glutes, Hamstrings", .posteriorChain),
            ("Single-Leg Glute Bridge", "Glutes, Hamstrings", .posteriorChain),
            ("Kickback (Glute)", "Glutes", .posteriorChain),
            ("Hip Abduction (Glute)", "Glutes", .posteriorChain),
            ("Cable Kickback", "Glutes", .posteriorChain),
        ]

        // MARK: Hips / adductors / flexors
        items += [
            ("Hip Adduction (Inner)", "Adductors", .legs),
            ("Copenhagen Plank", "Adductors", .legs),
            ("Hip Flexor Raise", "Hip Flexors", .legs),
            ("Hanging Knee Raise", "Hip Flexors", .legs),
            ("Captain's Chair Knee Raise", "Hip Flexors", .legs),
            ("Cable Hip Flexion", "Hip Flexors", .legs),
        ]

        // MARK: Calves / tibialis
        items += [
            ("Standing Calf Raise", "Calves", .legs),
            ("Seated Calf Raise", "Calves", .legs),
            ("Leg Press Calf Raise", "Calves", .legs),
            ("Donkey Calf Raise", "Calves", .legs),
            ("Tibialis Raise", "Tibialis", .legs),
            ("Wall Tibialis Raise", "Tibialis", .legs),
        ]

        // MARK: Core
        items += [
            ("Cable Crunch", "Core", .push),
            ("Hanging Leg Raise", "Core", .pull),
            ("Ab Wheel Rollout", "Core", .posteriorChain),
            ("Plank", "Core", .legs),
            ("Side Plank", "Core", .legs),
            ("Pallof Press", "Core", .push),
            ("Torso Rotation", "Core", .pull),
            ("Russian Twist", "Core", .pull),
            ("Dead Bug", "Core", .legs),
            ("Bird Dog", "Core", .posteriorChain),
        ]

        // MARK: Traps / upper back extras
        items += [
            ("Barbell Shrug", "Traps", .pull),
            ("Dumbbell Shrug", "Traps", .pull),
            ("Farmer Carry", "Traps, Core, Forearms", .pull),
            ("Y-Raise", "Rear Delts, Shoulders", .pull),
            ("Prone Y-T-W", "Rear Delts, Shoulders", .pull),
        ]

        return items
    }()

    // MARK: - Starter day plans (3–5 lifts each)
    //
    // Full catalog still seeds into the **library** (unassigned). Only these short
    // templates land on each day so new users add/swap instead of deleting 15+.
    // Names must match `exerciseCatalog` exactly.

    /// Beginner-friendly templates (compound-first, common gym equipment).
    static let starterDayPlans: [String: [String]] = [
        // PPL / PPL+PC — Muscle&Strength / Hevy-style beginners
        "Push": [
            "Dumbbell Bench Press",
            "Overhead Press",
            "Lateral Raise",
            "Triceps Pushdown",
        ],
        "Pull": [
            "Lat Pulldown",
            "Seated Cable Row",
            "Face Pull",
            "Dumbbell Curl",
        ],
        "Legs": [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ],
        // PPL + Posterior — hinge / glute focus day
        "Posterior Chain": [
            "Romanian Deadlift",
            "Hip Thrust",
            "Lying Hamstring Curl",
            "Back Extension",
        ],
        // Bro split (Arms / Legs / Full Body in preset)
        "Arms": [
            "Biceps Curl",
            "Triceps Pushdown",
            "Hammer Curl",
            "Lateral Raise",
        ],
        "Full Body": [
            "Goblet Squat",
            "Dumbbell Bench Press",
            "Seated Cable Row",
            "Overhead Press",
        ],
        // Upper / Lower
        "Upper": [
            "Dumbbell Bench Press",
            "Lat Pulldown",
            "Seated Cable Row",
            "Overhead Press",
            "Dumbbell Curl",
        ],
        "Lower": [
            "Goblet Squat",
            "Romanian Deadlift",
            "Leg Press",
            "Standing Calf Raise",
        ],
        // Orphan day names that may appear from older data
        "Chest": [
            "Dumbbell Bench Press",
            "Incline Dumbbell Press",
            "Cable Fly",
            "Triceps Pushdown",
        ],
        "Back": [
            "Lat Pulldown",
            "Seated Cable Row",
            "Face Pull",
            "Dumbbell Curl",
        ],
        "Shoulders": [
            "Overhead Press",
            "Lateral Raise",
            "Face Pull",
            "Rear Delt Fly",
        ],
    ]

    // MARK: - Seed / top-up

    /// - Parameter allowEmptyCatalogSeed: When false (iCloud still importing),
    ///   do not insert the full stock catalog into an empty store.
    static func seedIfNeeded(context: ModelContext, allowEmptyCatalogSeed: Bool = true) {
        seedSplitDaysIfNeeded(context: context)

        let hasSeeded = AppDefaults.local.bool(forKey: hasSeededExercisesKey)
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0

        if !hasSeeded && count == 0 {
            // ContentView waits on CloudKit when a remote split/plan exists, then
            // calls here. allowEmptyCatalogSeed is the only empty-store skip —
            // do not also bail on a KVS snapshot, or a reinstall never gets a
            // catalog fallback. Starters stay off restored days (apply-preset only).
            guard allowEmptyCatalogSeed else { return }
            insertCatalogExercises(context: context, existingNames: [], assignCatalogDays: false)
            ModelSave.logged(context, action: "SeedData")
            markCatalogSeeded()
            AppDefaults.local.set(catalogVersion, forKey: catalogVersionKey)
            persistDayPlanSnapshot(context: context)
            return
        }

        // Existing install (or iCloud data): only add *new* catalog lifts on version bumps.
        // Never re-insert names the user deleted from the library.
        markCatalogSeeded()
        topUpCatalogIfNeeded(context: context)
        stripUnusedStarterExtrasIfNeeded(context: context)
    }

    static func markCatalogSeeded() {
        AppDefaults.local.set(true, forKey: hasSeededExercisesKey)
    }

    /// Empty UI-test launches share the simulator's UserDefaults with earlier
    /// presets. Those presets mark the catalog seeded, which would skip the
    /// stock library and leave starter day plans with nothing to pin.
    ///
    /// This clears that flag only for the UI-test `empty` preset. A normal
    /// launch must not: someone who deleted every exercise would get the
    /// starter catalog seeded again.
    static func resetExerciseCatalogSeed() {
        #if DEBUG
        guard UITestLaunch.isEnabled, UITestLaunch.preset == .empty else { return }
        AppDefaults.local.set(false, forKey: hasSeededExercisesKey)
        AppDefaults.local.removeObject(forKey: catalogVersionKey)
        AppDefaults.local.removeObject(forKey: strippedUnusedStarterExtrasKey)
        #endif
    }

    /// Skip the unused-starter cleanup (restored backup or first-run templates).
    static func markDayPlansTrusted() {
        AppDefaults.local.set(true, forKey: strippedUnusedStarterExtrasKey)
    }

    /// One-time repair: if a day already has the user's lifts, drop unused
    /// starter-template names that a reinstall / CloudKit merge pinned back on.
    static func stripUnusedStarterExtrasIfNeeded(context: ModelContext) {
        guard !AppDefaults.local.bool(forKey: strippedUnusedStarterExtrasKey) else { return }
        let changed = stripUnusedStarterExtras(context: context)
        AppDefaults.local.set(true, forKey: strippedUnusedStarterExtrasKey)
        if changed {
            persistDayPlanSnapshot(context: context)
        }
    }

    /// Remove starter-template lifts that have no history from days that also
    /// contain at least one non-starter. Idempotent. Does not touch days that
    /// are only the starter template (true first-run).
    @discardableResult
    static func stripUnusedStarterExtras(context: ModelContext) -> Bool {
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        guard !all.isEmpty else { return false }
        var changed = false
        let preset = preferredPreset()
        var dayNames = Set(starterDayPlans.keys)
        if let overrides = preset?.starterDayPlanOverrides {
            dayNames.formUnion(overrides.keys)
        }

        for dayName in dayNames {
            guard let starterNames = starterPlan(forDay: dayName, preset: preset) else { continue }
            let day = DayType(rawValue: dayName)
            let starterSet = Set(starterNames.map { $0.lowercased() })
            let onDay = all.filter { $0.belongs(to: day) }
            let nonStarter = onDay.filter { !starterSet.contains($0.name.lowercased()) }
            guard !nonStarter.isEmpty else { continue }
            for exercise in onDay {
                guard starterSet.contains(exercise.name.lowercased()) else { continue }
                guard !exercise.hasTrainingHistory() else { continue }
                exercise.removeDayType(day)
                changed = true
            }
        }
        if changed {
            ModelSave.logged(context, action: "SeedData")
        }
        return changed
    }

    /// Current first-run / Settings preset, if one has been saved.
    static func preferredPreset() -> SplitPreset? {
        SplitPreset(rawValue: AppDefaults.local.string(forKey: preferredSplitPresetKey) ?? "")
    }

    /// Starter lifts for a day, using a preset override when it has one.
    static func starterPlan(forDay dayName: String, preset: SplitPreset? = nil) -> [String]? {
        if let override = preset?.starterDayPlanOverrides[dayName] {
            return override
        }
        return starterDayPlans[dayName]
    }

    /// Pin 3–5 starter lifts onto each active split day.
    /// - Parameter onlyIfDayEmpty: When true, skip days that already have exercises
    ///   (preserves user plans). When false, still only adds missing starters (no wipe).
    static func applyStarterDayPlans(context: ModelContext, onlyIfDayEmpty: Bool = true) {
        let splitRows = (try? context.fetch(
            FetchDescriptor<SplitDay>(sortBy: [SortDescriptor(\SplitDay.sortOrder)])
        )) ?? []
        let dayNames = splitRows
            .filter { !$0.includesAllExercises }
            .map(\.name)

        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var byName: [String: Exercise] = [:]
        for exercise in all {
            byName[exercise.name.lowercased()] = exercise
        }

        var changed = false
        for dayName in dayNames {
            let day = DayType(rawValue: dayName)
            let alreadyOnDay = all.filter { $0.belongs(to: day) }
            if onlyIfDayEmpty, !alreadyOnDay.isEmpty { continue }

            guard let plan = starterPlan(forDay: dayName, preset: preferredPreset()), !plan.isEmpty else { continue }

            // Place starters at the start of the day list.
            for (index, exerciseName) in plan.enumerated() {
                guard let exercise = byName[exerciseName.lowercased()] else { continue }
                let wasOnDay = exercise.belongs(to: day)
                if !wasOnDay {
                    exercise.addDayType(day)
                    changed = true
                }
                let current = exercise.sortIndex(for: day)
                if current != index {
                    exercise.setSortIndex(index, for: day)
                    changed = true
                }
            }
        }

        if changed {
            ModelSave.logged(context, action: "SeedData")
        }
    }

    /// Bump when the stock catalog gains new exercises so installs re-scan **once**.
    private static let catalogVersion = 2
    private static let catalogVersionKey = "exerciseCatalogVersion"

    /// Insert catalog lifts missing from the library **only when** the catalog version
    /// increased. If a user deletes a stock lift, it must not reappear on every launch.
    static func topUpCatalogIfNeeded(context: ModelContext) {
        let installedVersion = AppDefaults.local.integer(forKey: catalogVersionKey)
        guard installedVersion < catalogVersion else { return }

        let existing = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let existingNames = Set(existing.map { $0.name.lowercased() })
        let missing = exerciseCatalog.filter { !existingNames.contains($0.name.lowercased()) }

        if !missing.isEmpty {
            let baseOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
            insertCatalogExercises(
                context: context,
                existingNames: existingNames,
                sortOrderBase: baseOrder,
                only: missing,
                assignCatalogDays: false
            )
            ModelSave.logged(context, action: "SeedData")
        }
        AppDefaults.local.set(catalogVersion, forKey: catalogVersionKey)
    }

    /// - Parameter assignCatalogDays: When true (legacy), tags every lift with its
    ///   catalog home day (huge day lists). Prefer false + `applyStarterDayPlans`.
    private static func insertCatalogExercises(
        context: ModelContext,
        existingNames: Set<String>,
        sortOrderBase: Int = 0,
        only: [(name: String, muscle: String, day: DayType)]? = nil,
        assignCatalogDays: Bool = false
    ) {
        let source = only ?? exerciseCatalog
        var order = sortOrderBase
        for item in source {
            if existingNames.contains(item.name.lowercased()) { continue }
            Exercise.make(
                name: item.name,
                dayType: assignCatalogDays ? item.day : nil,
                muscleGroup: item.muscle,
                sortOrder: order,
                isCustom: false
            ).insertPinned(into: context)
            order += 1
        }
    }
}

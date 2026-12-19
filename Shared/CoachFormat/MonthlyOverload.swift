//  Shared by RockLog Progress and RockCoach client review.
//  Calendar-month progressive-overload recap. Derived view only.
//  Each month is a half-open local range [start, end): end is the first
//  instant of the next month and belongs to that next month only.
//  Best working set: heaviest non-warmup set; if weights tie, higher reps
//  wins; if those tie, the first occurrence is kept.
//  Modes are combined (unlike last-session compare / in-workout progression,
//  which stay per-mode). A monthly review answers “did this lift get heavier
//  or get more reps?” — endurance sets lose to a heavier strength top set.

import Foundation

nonisolated enum MonthlyOverload {

    /// Home-day label when a lift is not on any split day.
    static let unassignedDayName = "Unassigned"

    // MARK: - Public types

    struct WorkingSet: Equatable, Sendable {
        let weightLbs: Double
        let reps: Int

        /// Compact lift label, e.g. `"225×5"` or `"47.5×8"`.
        var formatted: String {
            "\(formatWeight(weightLbs))×\(reps)"
        }
    }

    /// How this month’s best set compares to last month’s.
    ///
    /// Missing a month is **not** treated as a zero — `.new` / `.missing`
    /// rather than inventing `0×0`. Deloads are `.down` without extra emphasis.
    enum Comparison: Equatable, Sendable {
        case up
        case down
        case flat
        case new
        case missing
    }

    struct SetInput: Equatable, Sendable {
        let weightLbs: Double
        let reps: Int
        var isWarmup: Bool = false
    }

    struct LiftInput: Equatable, Sendable {
        let exerciseID: UUID
        let exerciseName: String
        let dayTypeName: String
        let sortOrder: Int
        let sets: [SetInput]
    }

    struct SessionInput: Equatable, Sendable {
        let date: Date
        let lifts: [LiftInput]
    }

    struct Row: Equatable, Identifiable, Sendable {
        var id: UUID { exerciseID }
        let exerciseID: UUID
        let exerciseName: String
        let dayTypeName: String
        let sortOrder: Int
        let thisMonth: WorkingSet?
        let lastMonth: WorkingSet?
        let comparison: Comparison
        /// Short delta for the table: `"+5 lb"`, `"+1"`, `"="`, `"New"`, `"—"`.
        let deltaLabel: String
    }

    struct Group: Equatable, Identifiable, Sendable {
        var id: String { dayTypeName }
        let dayTypeName: String
        let rows: [Row]
    }

    struct Review: Equatable, Sendable {
        let thisMonthLabel: String
        let lastMonthLabel: String
        let thisMonthWorkoutCount: Int
        let lastMonthWorkoutCount: Int
        let groups: [Group]

        var rows: [Row] { groups.flatMap(\.rows) }
        var isEmpty: Bool { groups.isEmpty }
    }

    // MARK: - Calendar windows

    /// Zone for a coach's month table. The first recorded identifier wins.
    /// A file with no zone uses UTC, so the coach's phone zone cannot move
    /// a session across a month boundary.
    static func groupingTimeZone(recorded identifiers: [String]) -> TimeZone {
        for raw in identifiers {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let zone = TimeZone(identifier: trimmed) {
                return zone
            }
        }
        return TimeZone(secondsFromGMT: 0)!
    }

    /// Local calendar month as a half-open range `[start, end)`.
    ///
    /// `Calendar.dateInterval(of: .month)` reports `end` as the first instant of
    /// the next month. `DateInterval.contains` includes that instant, so a
    /// session logged at midnight on the 1st would count in both months
    /// (and December would keep January 1 when the range wraps the year).
    /// Membership here is `start <= date < end`. Length still comes from the
    /// calendar, so February (28 or 29) and DST months stay correct.
    nonisolated struct MonthWindow: Equatable, Sendable {
        let start: Date
        let end: Date

        func contains(_ date: Date) -> Bool {
            date >= start && date < end
        }
    }

    /// Half-open `[start, end)`. `DateInterval.contains` is closed on some
    /// SDKs, so the first instant of the next month would land in both windows.
    static func contains(_ date: Date, in window: MonthWindow) -> Bool {
        window.contains(date)
    }

    /// `[start, end)` of the calendar month containing `date`.
    static func monthInterval(containing date: Date, calendar: Calendar, timeZone: TimeZone) -> MonthWindow? {
        let resolved = resolvedCalendar(calendar, timeZone: timeZone)
        guard let interval = resolved.dateInterval(of: .month, for: date) else { return nil }
        return MonthWindow(start: interval.start, end: interval.end)
    }

    /// Calendar month immediately before `interval` (handles year wrap).
    static func previousMonthInterval(before interval: MonthWindow, calendar: Calendar, timeZone: TimeZone) -> MonthWindow? {
        let resolved = resolvedCalendar(calendar, timeZone: timeZone)
        guard let lastStart = resolved.date(byAdding: .month, value: -1, to: interval.start),
              let previous = resolved.dateInterval(of: .month, for: lastStart)
        else { return nil }
        return MonthWindow(start: previous.start, end: previous.end)
    }

    static func monthWindows(now: Date, calendar: Calendar, timeZone: TimeZone) -> (this: MonthWindow, last: MonthWindow)? {
        guard let thisMonth = monthInterval(containing: now, calendar: calendar, timeZone: timeZone),
              let lastMonth = previousMonthInterval(before: thisMonth, calendar: calendar, timeZone: timeZone)
        else { return nil }
        return (thisMonth, lastMonth)
    }

    private static func resolvedCalendar(_ calendar: Calendar, timeZone: TimeZone) -> Calendar {
        var copy = calendar
        copy.timeZone = timeZone
        return copy
    }

    // MARK: - Best-set rule

    /// Heaviest non-warmup set; weight ties break to higher reps.
    /// Equal weight+reps keeps the first occurrence (`max` only replaces on `<`).
    static func bestWorkingSet(in sets: [SetInput]) -> WorkingSet? {
        sets
            .filter { !$0.isWarmup }
            .max { lhs, rhs in
                if lhs.weightLbs != rhs.weightLbs {
                    return lhs.weightLbs < rhs.weightLbs
                }
                return lhs.reps < rhs.reps
            }
            .map { WorkingSet(weightLbs: $0.weightLbs, reps: $0.reps) }
    }

    static func compare(thisMonth: WorkingSet?, lastMonth: WorkingSet?) -> Comparison {
        switch (thisMonth, lastMonth) {
        case (nil, nil):
            return .flat
        case (_?, nil):
            return .new
        case (nil, _?):
            return .missing
        case let (current?, previous?):
            // A kg round-trip can move stored pounds by a few tenths. That is
            // not a heavier month. A half-pound step (0.5) still counts.
            if abs(current.weightLbs - previous.weightLbs) >= 0.5 {
                if current.weightLbs > previous.weightLbs { return .up }
                return .down
            }
            if current.reps > previous.reps { return .up }
            if current.reps < previous.reps { return .down }
            return .flat
        }
    }

    static func deltaLabel(thisMonth: WorkingSet?, lastMonth: WorkingSet?) -> String {
        switch compare(thisMonth: thisMonth, lastMonth: lastMonth) {
        case .new:
            return "New"
        case .missing:
            return "—"
        case .flat:
            return "="
        case .up, .down:
            guard let current = thisMonth, let previous = lastMonth else { return "—" }
            let weightDelta = current.weightLbs - previous.weightLbs
            if abs(weightDelta) >= 0.5 {
                let sign = weightDelta > 0 ? "+" : "−"
                return "\(sign)\(formatWeight(abs(weightDelta))) lb"
            }
            let repsDelta = current.reps - previous.reps
            let sign = repsDelta > 0 ? "+" : "−"
            return "\(sign)\(abs(repsDelta))"
        }
    }

    // MARK: - Review

    static func review(
        sessions: [SessionInput],
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone,
        dayOrder: [String] = []
    ) -> Review {
        let resolved = resolvedCalendar(calendar, timeZone: timeZone)
        guard let windows = monthWindows(now: now, calendar: resolved, timeZone: timeZone) else {
            return Review(
                thisMonthLabel: "",
                lastMonthLabel: "",
                thisMonthWorkoutCount: 0,
                lastMonthWorkoutCount: 0,
                groups: []
            )
        }

        let thisSessions = sessions.filter { windows.this.contains($0.date) }
        let lastSessions = sessions.filter { windows.last.contains($0.date) }

        let thisByExercise = bestSetsByExercise(in: thisSessions)
        let lastByExercise = bestSetsByExercise(in: lastSessions)

        var identity: [UUID: (name: String, day: String, sort: Int)] = [:]
        for session in thisSessions + lastSessions {
            for lift in session.lifts {
                if identity[lift.exerciseID] == nil {
                    identity[lift.exerciseID] = (lift.exerciseName, lift.dayTypeName, lift.sortOrder)
                }
            }
        }

        let ids = Set(thisByExercise.keys).union(lastByExercise.keys)
        let rows: [Row] = ids.compactMap { id in
            guard let meta = identity[id] else { return nil }
            let thisBest = thisByExercise[id]
            let lastBest = lastByExercise[id]
            guard thisBest != nil || lastBest != nil else { return nil }
            return Row(
                exerciseID: id,
                exerciseName: meta.name,
                dayTypeName: meta.day,
                sortOrder: meta.sort,
                thisMonth: thisBest,
                lastMonth: lastBest,
                comparison: compare(thisMonth: thisBest, lastMonth: lastBest),
                deltaLabel: deltaLabel(thisMonth: thisBest, lastMonth: lastBest)
            )
        }

        let grouped = Dictionary(grouping: rows, by: \.dayTypeName)
        let groups: [Group] = grouped.keys
            .sorted { lhs, rhs in
                let l = groupSortKey(lhs, dayOrder: dayOrder)
                let r = groupSortKey(rhs, dayOrder: dayOrder)
                if l.rank != r.rank { return l.rank < r.rank }
                return l.name.localizedCaseInsensitiveCompare(r.name) == .orderedAscending
            }
            .compactMap { name in
                let sortedRows = (grouped[name] ?? []).sorted { lhs, rhs in
                    if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                    return lhs.exerciseName.localizedCaseInsensitiveCompare(rhs.exerciseName) == .orderedAscending
                }
                return sortedRows.isEmpty ? nil : Group(dayTypeName: name, rows: sortedRows)
            }

        return Review(
            thisMonthLabel: monthLabel(windows.this, calendar: resolved),
            lastMonthLabel: monthLabel(windows.last, calendar: resolved),
            thisMonthWorkoutCount: thisSessions.count,
            lastMonthWorkoutCount: lastSessions.count,
            groups: groups
        )
    }

    /// Coach import path: sessions are `.rocklogcoach` documents.
    ///
    /// Exercise payloads use per-record IDs, so the same lift name across
    /// files is collapsed (case-insensitive). Grouping uses the session’s
    /// day type — coach files have no library home day.
    static func review(
        documents: [CoachSessionDocument],
        now: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> Review {
        var idsByName: [String: UUID] = [:]
        func identity(for name: String) -> UUID {
            let key = name.lowercased()
            if let existing = idsByName[key] { return existing }
            let id = UUID()
            idsByName[key] = id
            return id
        }

        var dayOrder: [String] = []
        var seenDays = Set<String>()
        for doc in documents.sorted(by: { $0.session.startedAt > $1.session.startedAt }) {
            let day = doc.session.dayType
            if !day.isEmpty, seenDays.insert(day).inserted {
                dayOrder.append(day)
            }
        }

        let sessions = documents.map { doc in
            SessionInput(
                date: doc.session.startedAt,
                lifts: doc.session.exercises.enumerated().map { index, exercise in
                    LiftInput(
                        exerciseID: identity(for: exercise.name),
                        exerciseName: exercise.name,
                        dayTypeName: doc.session.dayType.isEmpty ? unassignedDayName : doc.session.dayType,
                        sortOrder: index,
                        sets: exercise.sets.map {
                            SetInput(
                                weightLbs: $0.weightLbs,
                                reps: $0.reps,
                                isWarmup: $0.resolvedWarmup
                            )
                        }
                    )
                }
            )
        }

        return review(sessions: sessions, now: now, calendar: calendar, timeZone: timeZone, dayOrder: dayOrder)
    }

    // MARK: - Private

    private static func bestSetsByExercise(in sessions: [SessionInput]) -> [UUID: WorkingSet] {
        var collected: [UUID: [SetInput]] = [:]
        for session in sessions {
            for lift in session.lifts {
                collected[lift.exerciseID, default: []].append(contentsOf: lift.sets)
            }
        }
        var best: [UUID: WorkingSet] = [:]
        for (id, sets) in collected {
            if let winner = bestWorkingSet(in: sets) {
                best[id] = winner
            }
        }
        return best
    }

    private static func groupSortKey(_ name: String, dayOrder: [String]) -> (rank: Int, name: String) {
        if let index = dayOrder.firstIndex(of: name) {
            return (index, name)
        }
        if name == unassignedDayName {
            return (Int.max - 1, name)
        }
        return (Int.max, name)
    }

    private static func monthLabel(_ interval: MonthWindow, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? .current
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMM")
        return formatter.string(from: interval.start)
    }

    /// Whole pounds as `"225"`; otherwise one decimal (`"47.5"`).
    static func formatWeight(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(format: "%.1f", value)
    }
}

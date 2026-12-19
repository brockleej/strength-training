//  Nov 29 declutter (Lee approved): small rules for what the Focus screen shows
//  by default. Everything hidden here is still one tap away in the ••• menu.

import Foundation

enum FocusChipPolicy {
    /// The Assist chip sits on the Weight stepper only for lifts that use assist.
    static func showsAssist(
        loadMode: LoadMode,
        isAssistedNow: Bool,
        prefersAssist: Bool,
        historyHasAssist: Bool
    ) -> Bool {
        loadMode == .assist || isAssistedNow || prefersAssist || historyHasAssist
    }

    /// The Sides chip sits on the Reps stepper only for lifts logged per side.
    static func showsSides(
        isEachSideNow: Bool,
        historyHasEachSide: Bool,
        planHasEachSide: Bool,
        loggedHasEachSide: Bool
    ) -> Bool {
        isEachSideNow || historyHasEachSide || planHasEachSide || loggedHasEachSide
    }
}

/// "Swipe a set to delete" shows during the first few workouts, then hides.
/// Long-press still offers Edit and Delete.
enum SwipeHintPolicy {
    static let key = "focus.swipeHintSessions"
    static let sessionLimit = 3

    static func shows(seen: [String], session: String?) -> Bool {
        if let session, seen.contains(session) { return true }
        return seen.count < sessionLimit
    }

    /// Counts this workout once. No change after the limit or for a repeat.
    static func noting(session: String?, in seen: [String]) -> [String] {
        guard let session, !seen.contains(session), seen.count < sessionLimit else { return seen }
        return seen + [session]
    }

    static func seen() -> [String] {
        AppDefaults.local.stringArray(forKey: key) ?? []
    }

    static func note(session: String?) {
        let current = seen()
        let next = noting(session: session, in: current)
        if next != current { AppDefaults.local.set(next, forKey: key) }
    }
}

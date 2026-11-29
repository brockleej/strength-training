//  How steppers seed the *next* set after logging (and the first set of a lift).

import Foundation

/// Where the Focus weight/reps steppers get their next values.
enum SetPrefillMode: String, CaseIterable, Identifiable {
    /// Copy the set you just logged (good for straight sets: 225×5, 225×5…).
    case repeatLast
    /// Use last session’s set at the same position (good for ramps: 135 → 225 → 315).
    case matchHistory

    var id: String { rawValue }
}

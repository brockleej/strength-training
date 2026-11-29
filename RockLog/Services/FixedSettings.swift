//  Settings fixed to one value (Nov 29 slim build). Each used to be a
//  Settings choice; the value here is what a fresh install got by default.
//  They were phone-only UserDefaults, never in backups or program files,
//  so no file format changes. An old stored choice is ignored.

import SwiftUI

enum FixedSettings {
    /// Next set copies the same set number from last session (warm-up ramps).
    static let setPrefillMode: SetPrefillMode = .matchHistory
    /// With no plan, the first set starts from last time, not the suggestion.
    static let startingWeight: StartingWeightChoice = .lastTime
    /// Progression steps up after about 2 consistent sessions.
    static let progressionAggressiveness: ProgressionAggressiveness = .moderate
    /// No extra tap when 10 seconds of rest remain.
    static let restTapAtTen = false
    /// RockLog is always dark.
    static let colorScheme: ColorScheme = .dark
}

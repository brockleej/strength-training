//
//  MonthlyOverloadCard.swift
//  RockLog
//
//  Progress-tab month-over-month best-set recap. Shared table + uplift tokens.
//

import SwiftUI
import SwiftData

struct MonthlyOverloadCard: View {
    let review: MonthlyOverload.Review
    let exercises: [Exercise]
    let modelContext: ModelContext

    @State private var selectedExerciseID: UUID?

    var body: some View {
        MonthlyOverloadTable(
            review: review,
            palette: .uplift,
            emptyMessage: "Log a working set this month or last to compare each lift’s best set.",
            onSelect: { selectedExerciseID = $0.exerciseID },
            selectionHint: "Opens lift history"
        )
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.surface1)
        }
        .navigationDestination(item: $selectedExerciseID) { id in
            if let exercise = exercises.first(where: { $0.id == id }) {
                ExerciseDrillDownView(exercise: exercise, modelContext: modelContext)
            }
        }
    }
}

extension MonthlyOverloadPalette {
    static let uplift = MonthlyOverloadPalette(
        nest: Color.uplift.surface2,
        foreground: Color.uplift.fg,
        muted: Color.uplift.fgMuted,
        dim: Color.uplift.fgDim,
        faint: Color.uplift.fgFaint,
        accent: Color.uplift.accent,
        up: Color.uplift.up,
        down: Color.uplift.down,
        flat: Color.uplift.flat,
        hairline: Color.uplift.hairline,
        dayInk: { DayType(rawValue: $0).upliftInk }
    )
}

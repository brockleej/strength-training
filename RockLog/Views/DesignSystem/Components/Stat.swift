//
//  Stat.swift
//  RockLog
//

import SwiftUI

/// Eyebrow label + hero value + optional unit. 20pt value — stats cards.
struct Stat: View {
    let label: String
    let value: String
    var unit: String? = nil
    var tone: Color = .uplift.fg

    var body: some View {
        StatLayout(label: label, value: value, unit: unit, tone: tone, valueSize: 20, valueWeight: .semibold)
    }
}

/// 22pt value — History summary strip.
struct SummaryStat: View {
    let label: String
    let value: String
    var unit: String? = nil
    var tone: Color = .uplift.fg

    var body: some View {
        StatLayout(label: label, value: value, unit: unit, tone: tone, valueSize: 22, valueWeight: .bold)
    }
}

/// 28pt value — Workout Summary 2×2 grid.
struct BigStat: View {
    let label: String
    let value: String
    var unit: String? = nil
    var tone: Color = .uplift.fg

    var body: some View {
        StatLayout(label: label, value: value, unit: unit, tone: tone, valueSize: 28, valueWeight: .bold)
    }
}

private struct StatLayout: View {
    let label: String
    let value: String
    let unit: String?
    let tone: Color
    let valueSize: CGFloat
    let valueWeight: Font.Weight

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .textCase(.uppercase)
                .font(.uplift.text(11, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(Color.uplift.fgMuted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Num(value, size: valueSize, weight: valueWeight, color: tone)
                if let unit {
                    Text(unit)
                        .font(.uplift.text(12, weight: .medium))
                        .foregroundStyle(Color.uplift.fgMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)\(unit.map { " \($0)" } ?? "")")
    }
}

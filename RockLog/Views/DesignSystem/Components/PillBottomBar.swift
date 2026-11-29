//
//  PillBottomBar.swift
//  RockLog
//

import SwiftUI

/// Floating bottom action bar: blurred dark pill, hairline border, drop shadow.
/// Place via .safeAreaInset(edge: .bottom) or at the bottom of a ZStack.
/// Children lay out in an HStack(spacing: 8); primary buttons should use
/// 22pt-radius accent fills, secondary buttons transparent backgrounds.
struct PillBottomBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 8) { content }
            .padding(8)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.uplift.pillBg)
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 28, style: .continuous)
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.uplift.hairlineStrong, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.5), radius: 15, y: 8)
            .padding(.horizontal, 12)
    }
}

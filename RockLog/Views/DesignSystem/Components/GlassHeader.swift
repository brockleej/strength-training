//
//  GlassHeader.swift
//  RockLog
//

import SwiftUI

/// Frosted top header for in-workout screens: content row over a blur +
/// bgElev gradient that fades to transparent. Place in a ZStack(alignment: .top)
/// over the scroll content; scroll content should reserve ~56pt of clearance.
struct GlassHeader<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: Color.uplift.bgElev.opacity(0.85), location: 0),
                                .init(color: Color.uplift.bgElev.opacity(0.55), location: 0.7),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.7),
                                .init(color: .clear, location: 1),
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                    }
                    .ignoresSafeArea(edges: .top)
            }
    }
}

import SwiftUI

struct PosterQualityBadgeStack: View {
    let item: MediaItem
    var compact = false
    @AppStorage(PosterBadgePreferences.qualityKey) private var showsQuality = true

    private var badges: [PosterQualityBadge] {
        guard showsQuality else { return [] }
        return PosterQualityBadges.badges(for: item)
    }

    private var scale: CGFloat { PosterMetrics.badgeScale }

    var body: some View {
        if !badges.isEmpty {
            HStack(spacing: (compact ? 4 : 5) * scale) {
                ForEach(badges) { badge in
                    mark(badge)
                }
            }
            .padding((compact ? 6 : 7) * scale)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(badges.map(\.accessibilityLabel).joined(separator: ", "))
        }
    }

    private func mark(_ badge: PosterQualityBadge) -> some View {
        Text(badge.title)
            .font(.system(size: (compact ? 10 : 11) * scale, weight: .heavy))
            // Several badges on a TV poster can outgrow its width; shrink to fit on one
            // line rather than wrapping mid-word.
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.white)
            .padding(.horizontal, (compact ? 5 : 6) * scale)
            .padding(.vertical, (compact ? 2.5 : 3) * scale)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 3 * scale, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
    }
}

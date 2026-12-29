import SwiftUI

struct TitleAboutRow: View {
    let item: MediaItem
    var onMore: () -> Void

    @Environment(\.zelefinSidebarLayout) private var sidebarLayout

    private var cards: [TitleAboutCard] {
        TitleAboutCards.cards(for: item)
    }

    private var synopsisSize: CGSize {
        PosterMetrics.aboutSynopsisCardSize.scaled(by: sidebarLayout.scale)
    }

    private var ratingSize: CGSize {
        PosterMetrics.aboutRatingCardSize.scaled(by: sidebarLayout.scale)
    }

    private var cardPadding: CGFloat {
        #if os(tvOS)
        24
        #else
        12
        #endif
    }

    private var ratingIconSize: CGFloat {
        #if os(tvOS)
        40
        #else
        26
        #endif
    }

    private var sectionSpacing: CGFloat {
        #if os(tvOS)
        18
        #else
        12
        #endif
    }

    private var scrollHeight: CGFloat {
        #if os(tvOS)
        synopsisSize.height + 16
        #else
        synopsisSize.height
        #endif
    }

    var body: some View {
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                SectionHeader(title: AppLanguage.string("detail.about", default: "About"), showsChevron: false)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: PosterMetrics.rowSpacing) {
                        ForEach(cards) { card in
                            aboutCard(card)
                        }
                    }
                    .padding(.horizontal, DetailRowLayout.inset)
                    #if os(tvOS)
                    .padding(.vertical, 8)
                    #endif
                }
                .frame(height: scrollHeight)
                #if os(tvOS)
                .scrollClipDisabled()
                .focusSection()
                #endif
            }
        }
    }

    @ViewBuilder
    private func aboutCard(_ card: TitleAboutCard) -> some View {
        switch card {
        case let .synopsis(title, genres, overview):
            synopsisCard(title: title, genres: genres, overview: overview)
        case let .tomatometer(score, isFresh, meaning):
            tvFocusableRating {
                ratingCard(
                    icon: {
                        Image(isFresh ? "TomatometerFresh" : "TomatometerSplat")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: ratingIconSize, height: ratingIconSize)
                            .accessibilityHidden(true)
                    },
                    value: "\(score)%",
                    label: "TOMATOMETER",
                    meaning: meaning,
                    accessibilityLabel: "Rotten Tomatoes \(score) percent. \(meaning)"
                )
            }
        case let .audience(score, meaning):
            tvFocusableRating {
                ratingCard(
                    icon: {
                        Image(systemName: "star.fill")
                            #if os(tvOS)
                            .font(.system(size: 34, weight: .semibold))
                            #else
                            .font(.system(size: 22, weight: .semibold))
                            #endif
                            .foregroundStyle(.yellow)
                            .accessibilityHidden(true)
                    },
                    value: score,
                    label: "AUDIENCE",
                    meaning: meaning,
                    accessibilityLabel: "Audience score \(score). \(meaning)"
                )
            }
        case let .commonSense(age, meaning):
            tvFocusableRating {
                ratingCard(
                    icon: {
                        Image(systemName: "checkmark.circle.fill")
                            #if os(tvOS)
                            .font(.system(size: 36, weight: .semibold))
                            #else
                            .font(.system(size: 24, weight: .semibold))
                            #endif
                            .foregroundStyle(Color(red: 0.20, green: 0.78, blue: 0.35))
                            .accessibilityHidden(true)
                    },
                    value: age,
                    label: "COMMON SENSE",
                    meaning: meaning,
                    accessibilityLabel: "Common Sense \(age). \(meaning)"
                )
            }
        }
    }

    @ViewBuilder
    private func tvFocusableRating<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(tvOS)
        Button(action: {}) {
            content()
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        #else
        content()
        #endif
    }

    @ViewBuilder
    private func synopsisCard(title: String, genres: String?, overview: String?) -> some View {
        if let overview, !overview.isEmpty {
            Button {
                if SpoilerProtection.uncoverIfNeeded(item) { return }
                onMore()
            } label: {
                synopsisCardChrome(title: title, genres: genres, overview: overview)
                    #if os(tvOS)
                    .modifier(TVLoginFocus(cornerRadius: PosterMetrics.aboutCardCornerRadius))
                    #endif
            }
            #if os(tvOS)
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
            #else
            .buttonStyle(.plain)
            #endif
            .accessibilityLabel("About \(title)")
            .accessibilityHint(AppLanguage.string("ui.shows_the_full_description", default: "Shows the full description"))
        } else {
            synopsisCardChrome(title: title, genres: genres, overview: nil)
        }
    }

    private func synopsisCardChrome(title: String, genres: String?, overview: String?) -> some View {
        VStack(alignment: .leading, spacing: synopsisSpacing) {
            Text(title)
                #if os(tvOS)
                .font(.system(size: 30, weight: .semibold))
                #else
                .font(.subheadline.weight(.semibold))
                #endif
                .foregroundStyle(.white)
                .lineLimit(2)
            if let genres {
                Text(genres)
                    #if os(tvOS)
                    .font(.system(size: 22, weight: .semibold))
                    #else
                    .font(.caption2.weight(.semibold))
                    #endif
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
            if let overview, !overview.isEmpty {
                SpoilerOverview(item: item, interactive: false) {
                    synopsisBody(overview)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(cardPadding)
        .frame(width: synopsisSize.width, height: synopsisSize.height, alignment: .topLeading)
        .zelefinLiquidGlassCard(cornerRadius: PosterMetrics.aboutCardCornerRadius, interactive: true)
    }

    private func synopsisBody(_ overview: String) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Text(overview)
                #if os(tvOS)
                .font(.system(size: 24))
                #else
                .font(.caption)
                #endif
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.leading)
                #if os(tvOS)
                .lineLimit(5)
                #else
                .lineLimit(4)
                #endif
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.trailing, 4)
                .mask {
                    HStack(spacing: 0) {
                        Rectangle().fill(.black)
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        #if os(tvOS)
                            .frame(width: 56)
                        #else
                            .frame(width: 36)
                        #endif
                        Color.clear
                        #if os(tvOS)
                            .frame(width: 52)
                        #else
                            .frame(width: 40)
                        #endif
                    }
                }

            if !SpoilerProtection.isConcealed(item) && !SpoilerReveal.shared.isPending(item.id) {
                HStack(spacing: 0) {
                    Text(AppLanguage.string("detail.more_caps", default: "MORE"))
                        #if os(tvOS)
                        .font(.system(size: 22, weight: .bold))
                        #else
                        .font(.caption.weight(.bold))
                        #endif
                        .foregroundStyle(.white.opacity(0.55))
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func ratingCard<Icon: View>(
        @ViewBuilder icon: () -> Icon,
        value: String,
        label: String,
        meaning: String,
        accessibilityLabel: String
    ) -> some View {
        VStack(alignment: .leading, spacing: ratingStackSpacing) {
            HStack(alignment: .center, spacing: ratingIconSpacing) {
                icon()
                Text(value)
                    #if os(tvOS)
                    .font(.system(size: 44, weight: .bold))
                    #else
                    .font(.title2.weight(.bold))
                    #endif
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(label)
                #if os(tvOS)
                .font(.system(size: 18, weight: .semibold))
                #else
                .font(.caption2.weight(.semibold))
                #endif
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(meaning)
                #if os(tvOS)
                .font(.system(size: 22))
                #else
                .font(.caption)
                #endif
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(cardPadding)
        .frame(width: ratingSize.width, height: ratingSize.height, alignment: .topLeading)
        .zelefinLiquidGlassCard(cornerRadius: PosterMetrics.aboutCardCornerRadius)
        #if os(tvOS)
        .modifier(TVLoginFocus(cornerRadius: PosterMetrics.aboutCardCornerRadius))
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var synopsisSpacing: CGFloat {
        #if os(tvOS)
        10
        #else
        4
        #endif
    }

    private var ratingStackSpacing: CGFloat {
        #if os(tvOS)
        12
        #else
        6
        #endif
    }

    private var ratingIconSpacing: CGFloat {
        #if os(tvOS)
        10
        #else
        6
        #endif
    }
}

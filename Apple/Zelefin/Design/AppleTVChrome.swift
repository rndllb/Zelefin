import SwiftUI
import UIKit

extension CGSize {
    func scaled(by factor: CGFloat) -> CGSize {
        CGSize(width: width * factor, height: height * factor)
    }
}

/// Horizontal pill that keeps circular end caps. Scaling a capsule in X flattens the
/// leading radius, so the fill is sized by width instead.
struct CapsuleProgressBar: View {
    var progress: Double
    var width: CGFloat
    var height: CGFloat
    var track: Color = Color.black.opacity(0.28)
    var fill: Color = Color.black.opacity(0.82)

    var body: some View {
        let clamped = min(1, max(0, progress))
        Capsule()
            .fill(track)
            .overlay(alignment: .leading) {
                if clamped > 0 {
                    Capsule()
                        .fill(fill)
                        .frame(width: max(height, width * clamped), height: height)
                }
            }
            .clipShape(Capsule())
            .frame(width: width, height: height)
    }
}

enum PosterMetrics {
    static var landscapeSize: CGSize {
        #if os(tvOS)
        CGSize(width: 460, height: 259)
        #else
        CGSize(width: 280, height: 158)
        #endif
    }

    static func landscapeSize(width: CGFloat) -> CGSize {
        CGSize(width: width, height: (width * 158 / 280).rounded())
    }

    /// Episode still width; text stacks tightly under the image.
    static var episodeCardWidth: CGFloat {
        #if os(tvOS)
        // Near the landscape shelf cards so season rows read at TV size, not phone size.
        420
        #else
        252
        #endif
    }

    /// The text stacked under an episode still.
    static var episodeTextHeight: CGFloat {
        #if os(tvOS)
        128
        #else
        132
        #endif
    }

    static var episodeCardSize: CGSize {
        episodeCardSize(width: episodeCardWidth)
    }

    static func episodeCardSize(width: CGFloat) -> CGSize {
        CGSize(width: width, height: (width * 9 / 16) + episodeTextHeight)
    }

    static var portraitSize: CGSize {
        #if os(tvOS)
        CGSize(width: 240, height: 360)
        #else
        CGSize(width: 124, height: 186)
        #endif
    }

    /// Corner tags (quality, rating, watched) are sized for the small phone poster, while the
    /// TV poster is roughly twice as large, so the tags grow with it on Apple TV.
    static var badgeScale: CGFloat {
        #if os(tvOS)
        1.7
        #else
        1
        #endif
    }

    /// Cast portraits on a title page. Phone keeps the compact circle; Apple TV is sized for the couch.
    static var castPhotoSize: CGFloat {
        #if os(tvOS)
        176
        #else
        110
        #endif
    }

    static var aboutCardHeight: CGFloat {
        #if os(tvOS)
        292
        #else
        164
        #endif
    }

    static var aboutSynopsisCardSize: CGSize {
        #if os(tvOS)
        CGSize(width: 640, height: aboutCardHeight)
        #else
        CGSize(width: 304, height: aboutCardHeight)
        #endif
    }

    static var aboutRatingCardSize: CGSize {
        #if os(tvOS)
        CGSize(width: 268, height: aboutCardHeight)
        #else
        CGSize(width: 152, height: aboutCardHeight)
        #endif
    }

    static var aboutCardCornerRadius: CGFloat { cornerRadius }

    /// Continuous squircle for posters, shelf cards, and content tiles.
    static var cornerRadius: CGFloat {
        #if os(tvOS)
        28
        #else
        16
        #endif
    }

    /// Nested / compact artwork (fan stacks, search thumbs, sheet posters).
    static var thumbCornerRadius: CGFloat {
        #if os(tvOS)
        14
        #else
        10
        #endif
    }

    /// Quality, rating, and similar corner tags on posters.
    static var tagCornerRadius: CGFloat {
        6 * badgeScale
    }

    static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    static var thumbShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: thumbCornerRadius, style: .continuous)
    }

    static var tagShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: tagCornerRadius, style: .continuous)
    }

    static var rowSpacing: CGFloat {
        #if os(tvOS)
        28
        #else
        10
        #endif
    }

    static var heroHeight: CGFloat {
        heroHeight(for: CGSize(width: 390, height: 844))
    }

    static func heroHeight(for size: CGSize) -> CGFloat {
        #if os(tvOS)
        // Tall enough that bottom-aligned logos clear the floating top dock.
        min(780, max(520, size.height * 0.70))
        #else
        HeroSizePreferences.current.height(for: size)
        #endif
    }

}

/// Holds the hero height measured when a page first appears. The tab bar and mini player
/// change the available height as they collapse on scroll; re-measuring made the hero resize.
struct HeroHeightLock: Equatable {
    private var width: CGFloat = 0
    private var locked: CGFloat?

    func height(for size: CGSize) -> CGFloat {
        if let locked, width == size.width { return locked }
        return PosterMetrics.heroHeight(for: size)
    }

    mutating func lock(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        guard locked == nil || width != size.width else { return }
        width = size.width
        locked = PosterMetrics.heroHeight(for: size)
    }
}

/// Size fed into `HeroHeightLock` so Home and every pushed detail hero share one vertical line.
enum HeroLayoutMetrics {
    /// On Apple TV, root and NavigationStack pages disagree about `GeometryProxy` height after
    /// `ignoresSafeArea`. Always size against the screen minus the top overscan.
    @MainActor
    static func containerSize(width: CGFloat, layoutHeight: CGFloat) -> CGSize {
        #if os(tvOS)
        CGSize(width: width, height: max(1, UIScreen.main.bounds.height - ScreenInsets.top))
        #else
        CGSize(width: width, height: layoutHeight)
        #endif
    }
}

enum PosterChrome {
    /// Hairline around cover art — same overlay as Vellum’s `AlbumArtworkView`.
    static let outlineWidth: CGFloat = 1

    /// The Mac's rim is about a third white, so it reads on black artwork and on the grey page.
    static func outline(for colorScheme: ColorScheme) -> Color {
        #if targetEnvironment(macCatalyst)
        Color.primary.opacity(colorScheme == .dark ? 0.3 : 0.18)
        #else
        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)
        #endif
    }
}

private struct PosterCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    PosterChrome.outline(for: colorScheme),
                    lineWidth: PosterChrome.outlineWidth
                )
            }
    }
}

extension View {
    /// Clips artwork and draws Vellum’s cover-art hairline on top.
    func posterCard(cornerRadius: CGFloat = PosterMetrics.cornerRadius) -> some View {
        modifier(PosterCardModifier(cornerRadius: cornerRadius))
    }
}

struct PosterImage: View {
    let url: URL?
    var aspectRatio: CGFloat = 2 / 3
    var contentMode: ContentMode = .fill
    var fill: Color?
    var progressTint: Color = Color.white.opacity(0.6)
    @Environment(\.libraryArtworkRevision) private var artworkRevision
    @Environment(\.zelefinSurfaces) private var surfaces
    @State private var image: UIImage?
    @State private var isLoading = true
    #if os(tvOS)
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetId = AccentPreferences.defaultId
    #endif

    var body: some View {
        ZStack {
            Rectangle()
                .fill(fill ?? surfaces.raised)
            if let shown = image ?? url.flatMap({ ArtworkCache.shared.image(for: $0) }) {
                Image(uiImage: shown)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isLoading {
                SkeletonBlock(cornerRadius: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        #if os(tvOS)
        .preference(key: ArtworkColorKey.self, value: artworkColor)
        #endif
        .task(id: "\(url?.absoluteString ?? "")-\(artworkRevision)") { await load() }
    }

    #if os(tvOS)
    private var artworkColor: String? {
        guard accentPresetId == AccentPreferences.artworkId, let url,
              let shown = image ?? ArtworkCache.shared.image(for: url) else { return nil }
        return ArtworkColor.hex(of: shown, url: url)
    }
    #endif

    private func load() async {
        guard let url else {
            image = nil
            isLoading = false
            return
        }
        if let cached = ArtworkCache.shared.image(for: url) {
            image = cached
            isLoading = false
            return
        }
        image = nil
        isLoading = true
        let loaded = await ArtworkCache.shared.loadRetrying(from: url)
        // A card scrolled away mid-fetch keeps its skeleton for when it comes back.
        guard !Task.isCancelled else { return }
        image = loaded
        isLoading = false
    }
}

/// What a scrolling page shows before its first titles arrive.
struct PageLoadingIndicator: View {
    var body: some View {
        SkeletonGrid()
    }
}

struct CatalogIndexBar: View {
    var progress: CatalogIndexProgress?

    var body: some View {
        if let progress {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(progress.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer(minLength: 8)
                    Text(progress.countLabel)
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.white.opacity(0.45))
                }
                CatalogIndexTrack(fraction: progress.fraction, isDeterminate: progress.isDeterminate)
            }
            #if os(tvOS)
            // Same left and right edges as the first and last poster in a row.
            .padding(.horizontal, 79)
            .padding(.top, 8)
            .padding(.bottom, 20)
            #else
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 10)
            #endif
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(progress.label)
            .accessibilityValue(progress.countLabel)
        }
    }
}

private struct CatalogIndexTrack: View {
    var fraction: CGFloat
    var isDeterminate: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(Color.white.opacity(isDeterminate ? 0.7 : 0.28))
                    .frame(width: max(10, geo.size.width * (isDeterminate ? fraction : 0.32)))
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.2), value: fraction)
    }
}

/// UIImageView fills its SwiftUI frame; resizable Image often letterboxes instead.
private final class FillingUIImageView: UIImageView {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }
}

private struct FillingImageView: UIViewRepresentable {
    var image: UIImage?

    func makeUIView(context: Context) -> FillingUIImageView {
        let view = FillingUIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .clear
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: FillingUIImageView, context: Context) {
        view.image = image
    }
}

struct SectionHeader: View {
    let title: String
    var showsChevron = true

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                #if os(tvOS)
                .font(.system(size: 28, weight: .semibold))
                #else
                .font(.title3.weight(.semibold))
                #endif
                .foregroundStyle(.white)
            if showsChevron {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 0)
        }
        #if os(tvOS)
        // Same left edge as Home hero copy and shelf cards.
        .padding(.horizontal, TVHomeLayout.margin)
        #else
        .padding(.horizontal, PosterGridLayout.horizontalInset)
        #endif
    }
}

struct LandscapeCard: View {
    let item: MediaItem
    let imageURL: URL?
    var showsOverflowIcon = true
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(DownloadStore.self) private var downloads
    @Environment(SessionStore.self) private var session

    private var size: CGSize {
        if let width { return PosterMetrics.landscapeSize(width: width) }
        return PosterMetrics.landscapeSize.scaled(by: sidebarLayout.scale)
    }

    var body: some View {
        PosterImage(url: downloads.posterURL(for: item, account: session.session, remote: imageURL), aspectRatio: 16 / 9)
            .frame(width: size.width, height: size.height)
            .spoilerBlur(item)
            .clipped()
            .overlay(alignment: .bottom) {
                footer
            }
            .overlay {
                DownloadCoverBadge(item: item)
            }
            .posterCard()
            .overlay(alignment: .topLeading) {
                PosterQualityBadgeStack(item: item, compact: true)
            }
            .frame(width: size.width, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityCaption)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 44)
            .overlay(alignment: .bottom) {
                HStack(spacing: 6) {
                    if item.showsResumeProgress {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        resumeBar
                    }
                    if let caption = item.continueWatchingCaption {
                        Text(caption)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    if showsOverflowIcon {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 18, weight: .bold))
                    } else {
                        Color.clear
                            .frame(width: 18, height: 18)
                    }
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }
        }
        .allowsHitTesting(false)
    }

    private var resumeBar: some View {
        CapsuleProgressBar(
            progress: item.progress,
            width: 22,
            height: 3.5,
            track: .white.opacity(0.32),
            fill: .white.opacity(0.75)
        )
    }

    private var accessibilityCaption: String {
        var parts = [item.name, item.continueWatchingCaption].compactMap { $0 }
        if let download = downloads.coverMark(for: item, account: session.session).accessibilityCaption {
            parts.append(download)
        }
        let quality = PosterQualityBadges.badges(for: item).map(\.accessibilityLabel)
        if !quality.isEmpty {
            parts.append(contentsOf: quality)
        }
        return parts.joined(separator: ", ")
    }
}

struct ReplayLandscapeCard: View {
    let item: MediaItem
    let imageURL: URL?
    var showsOverflowIcon = true
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(DownloadStore.self) private var downloads
    @Environment(SessionStore.self) private var session

    private var size: CGSize {
        if let width { return PosterMetrics.landscapeSize(width: width) }
        return PosterMetrics.landscapeSize.scaled(by: sidebarLayout.scale)
    }

    var body: some View {
        PosterImage(url: downloads.posterURL(for: item, account: session.session, remote: imageURL), aspectRatio: 16 / 9)
            .frame(width: size.width, height: size.height)
            .overlay {
                DownloadCoverBadge(item: item)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 62 * sidebarLayout.scale)
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.continueWatchingTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 10, weight: .bold))
                                if let caption = item.recentlyWatchedCaption {
                                    Text(caption)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                }
                            }
                            .opacity(0.78)
                        }
                        Spacer(minLength: 4)
                        if showsOverflowIcon {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 18, weight: .bold))
                                .padding(.bottom, 2)
                        } else {
                            Color.clear
                                .frame(width: 18, height: 18)
                                .padding(.bottom, 2)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            .posterCard()
            .overlay(alignment: .topLeading) {
                PosterQualityBadgeStack(item: item, compact: true)
            }
            .frame(width: size.width, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibilityCaption)
    }

    private var accessibilityCaption: String {
        var parts = [item.continueWatchingTitle, item.recentlyWatchedCaption].compactMap { $0 }
        if let download = downloads.coverMark(for: item, account: session.session).accessibilityCaption {
            parts.append(download)
        }
        let quality = PosterQualityBadges.badges(for: item).map(\.accessibilityLabel)
        if !quality.isEmpty {
            parts.append(contentsOf: quality)
        }
        return parts.joined(separator: ", ")
    }
}

struct TrailerLandscapeCard: View {
    let title: String
    let caption: String
    let imageURL: URL?
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout

    private var size: CGSize {
        if let width { return CGSize(width: width, height: (width * 9 / 16).rounded()) }
        return PosterMetrics.landscapeSize.scaled(by: sidebarLayout.scale)
    }

    var body: some View {
        PosterImage(url: imageURL, aspectRatio: 16 / 9)
            .frame(width: size.width, height: size.height)
            .overlay {
                Image(systemName: "play.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.48), in: Circle())
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.55), lineWidth: 0.8)
                    }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 62 * sidebarLayout.scale)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(caption)
                            .font(.caption2.weight(.semibold))
                            .opacity(0.78)
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            .posterCard()
            .frame(width: size.width, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title), \(caption)")
            .accessibilityAddTraits(.isButton)
    }
}

struct EpisodeShowcaseCard: View {
    let item: MediaItem
    let imageURL: URL?
    var showsOverflowIcon = true
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(DownloadStore.self) private var downloads
    @Environment(SessionStore.self) private var session
    @AppStorage(PosterBadgePreferences.watchedKey) private var showsWatched = true

    private var size: CGSize {
        if let width { return PosterMetrics.episodeCardSize(width: width) }
        return PosterMetrics.episodeCardSize.scaled(by: sidebarLayout.scale)
    }
    private var imageHeight: CGFloat { size.width * 9 / 16 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PosterImage(
                url: downloads.posterURL(for: item, account: session.session, remote: imageURL),
                aspectRatio: 16 / 9
            )
                .frame(width: size.width, height: imageHeight)
                .spoilerBlur(item)
                .clipped()
                .overlay {
                    DownloadCoverBadge(item: item, padded: false)
                }
                .overlay(alignment: .topTrailing) {
                    if showsWatched, item.isWatched {
                        PosterWatchedMark(size: markSize)
                            .padding(markPadding)
                    }
                }
                .posterCard()

            VStack(alignment: .leading, spacing: 0) {
                Text(item.episodeOrdinalLabel ?? " ")
                    #if os(tvOS)
                    .font(.system(size: 17, weight: .semibold))
                    #else
                    .font(.caption2.weight(.semibold))
                    #endif
                    .tracking(0.7)
                    .foregroundStyle(.white.opacity(0.55))
                    .opacity(item.episodeOrdinalLabel == nil ? 0 : 1)
                    .lineLimit(1)
                    .padding(.bottom, 3)

                Text(item.name)
                    #if os(tvOS)
                    .font(.system(size: 24, weight: .semibold))
                    #else
                    .font(.subheadline.weight(.semibold))
                    #endif
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.bottom, 4)

                SpoilerOverview(item: item, interactive: false) {
                    Text(item.overview ?? " ")
                        #if os(tvOS)
                        // TV Dynamic Type makes `.caption` oversized for this dense blurb.
                        .font(.system(size: 17, weight: .regular))
                        #else
                        .font(.caption)
                        #endif
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(3)
                        .truncationMode(.tail)
                }
                #if os(tvOS)
                .frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54, alignment: .topLeading)
                #else
                .frame(maxWidth: .infinity, minHeight: 48, maxHeight: 48, alignment: .topLeading)
                #endif
                .padding(.bottom, 8)

                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        #if os(tvOS)
                        .font(.system(size: 14, weight: .bold))
                        #else
                        .font(.system(size: 9, weight: .bold))
                        #endif
                    if let runtime = item.runtimeLabel {
                        Text(runtime)
                            #if os(tvOS)
                            .font(.system(size: 17, weight: .semibold))
                            #else
                            .font(.caption.weight(.semibold))
                            #endif
                            .monospacedDigit()
                    }
                    Spacer(minLength: 4)
                    if showsOverflowIcon {
                        Image(systemName: "ellipsis")
                            #if os(tvOS)
                            .font(.system(size: 22, weight: .bold))
                            #else
                            .font(.system(size: 16, weight: .bold))
                            #endif
                            .foregroundStyle(.white.opacity(0.72))
                    } else {
                        Color.clear
                            #if os(tvOS)
                            .frame(width: 22, height: 22)
                            #else
                            .frame(width: 16, height: 16)
                            #endif
                    }
                }
                .foregroundStyle(.white.opacity(0.84))
            }
            #if os(tvOS)
            .padding(.top, 10)
            .padding(.bottom, 12)
            #else
            .padding(.top, 8)
            .padding(.bottom, 10)
            #endif
            .frame(width: size.width, height: size.height - imageHeight, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        // No card behind the text, so the whole area has to be made tappable.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityCaption)
        .accessibilityAddTraits(.isButton)
    }

    private var markSize: CGFloat {
        22 * PosterMetrics.badgeScale
    }

    private var markPadding: CGFloat {
        8 * PosterMetrics.badgeScale
    }

    private var accessibilityCaption: String {
        var parts = [item.episodeOrdinalLabel, item.name, item.runtimeLabel].compactMap { $0 }
        if item.isWatched {
            parts.append("Watched")
        }
        if let download = downloads.coverMark(for: item, account: session.session).accessibilityCaption {
            parts.append(download)
        }
        return parts.joined(separator: ", ")
    }
}

struct LabeledPortraitCard: View {
    let title: String
    let imageURL: URL?
    var collection: MediaItem? = nil
    var washColor: Color? = nil
    var width: CGFloat? = nil
    var height: CGFloat? = nil
    var cornerRadius: CGFloat = PosterMetrics.cornerRadius
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout

    private var fittedWidth: CGFloat {
        width ?? PosterMetrics.portraitSize.width * sidebarLayout.scale
    }

    private var fittedHeight: CGFloat {
        height ?? PosterMetrics.portraitSize.height * sidebarLayout.scale
    }

    static func genreWash(for title: String) -> Color {
        let palette: [(hue: Double, saturation: Double, brightness: Double)] = [
            (0.00, 0.98, 0.96),
            (0.07, 1.00, 1.00),
            (0.13, 1.00, 1.00),
            (0.32, 0.95, 0.88),
            (0.47, 1.00, 0.92),
            (0.54, 1.00, 1.00),
            (0.60, 0.95, 1.00),
            (0.72, 0.88, 1.00),
            (0.83, 0.92, 1.00),
            (0.92, 0.90, 1.00)
        ]
        let hash = title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) &* 37 }
        let swatch = palette[abs(hash) % palette.count]
        return Color(hue: swatch.hue, saturation: swatch.saturation, brightness: swatch.brightness)
    }

    var body: some View {
        ZStack {
            fallbackFill
            if let collection, collection.usesGeneratedCollage {
                CollectionCover(item: collection, width: fittedWidth, height: fittedHeight)
            } else {
                PosterImage(url: imageURL)
            }
        }
        .frame(width: fittedWidth, height: fittedHeight)
        .overlay {
            if let washColor {
                washColor.opacity(0.70)
            }
        }
        .overlay {
            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .center,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .bottomLeading) {
            Text(title)
                .font(titleFont)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: max(0, fittedWidth - textInset * 2), alignment: .leading)
                .padding(.leading, textInset)
                .padding(.bottom, textInset)
        }
        .clipped()
        .posterCard(cornerRadius: cornerRadius)
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityLabel(title)
    }

    private var textInset: CGFloat {
        #if os(tvOS)
        14
        #else
        8
        #endif
    }

    private var titleFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .bold)
        #else
        .subheadline.weight(.bold)
        #endif
    }

    private var fallbackFill: some View {
        Rectangle()
            .fill(Self.genreWash(for: title))
    }
}

extension MediaItem {
    /// Jellyfin draws an untagged box-set Primary as a 2×2 collage and leaves a grey cell
    /// when a child has no poster.
    var usesGeneratedCollage: Bool {
        kind == .collection && primaryImageTag == nil && posterURL == nil
    }
}

private struct CollectionCover: View {
    @Environment(SessionStore.self) private var session
    let item: MediaItem
    let width: CGFloat
    let height: CGFloat
    @State private var members: [MediaItem]?

    var body: some View {
        Group {
            if let members {
                let posters = Array(members.prefix(4))
                if posters.isEmpty {
                    PosterImage(url: session.library?.primaryURL(for: item))
                } else {
                    CollectionCollage(posters: posters)
                }
            } else {
                // Keep the server primary (or raised fill) up while members load.
                // A near-black placeholder looked like a missing card background, and a
                // cancelled LazyVGrid task used to leave that hole forever.
                PosterImage(url: session.library?.primaryURL(for: item))
            }
        }
        .frame(width: width, height: height)
        .task(id: item.id) {
            let loaded = await Self.posterMembers(for: item.id, library: session.library)
            if Task.isCancelled {
                if members == nil { members = [] }
                return
            }
            members = loaded
        }
    }

    private static func posterMembers(for parentID: String, library: (any LibraryServing)?) async -> [MediaItem] {
        switch library {
        case let client as JellyfinLibraryClient:
            return await client.collectionPosterMembers(parentID: parentID)
        case let client as EmbyLibraryClient:
            return await client.collectionPosterMembers(parentID: parentID)
        default:
            return []
        }
    }
}

private struct CollectionCollage: View {
    @Environment(SessionStore.self) private var session
    let posters: [MediaItem]

    var body: some View {
        let rows: [[MediaItem]] = posters.count <= 2
            ? [posters]
            : [Array(posters.prefix(2)), Array(posters.dropFirst(2).prefix(2))]
        GeometryReader { geo in
            let gaps = CGFloat(max(rows.count - 1, 0))
            let rowHeight = max(0, (geo.size.height - gaps) / CGFloat(rows.count))
            VStack(spacing: 1) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 1) {
                        ForEach(row) { poster in
                            PosterImage(
                                url: session.library?.primaryURL(for: poster),
                                contentMode: .fill,
                                fill: Color(red: 0.11, green: 0.11, blue: 0.11)
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(height: rowHeight)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Accent-tinted card with the genre mark and name in Outfit Bold, like Android's `GenreCard`.
struct GenrePosterCard: View {
    let title: String
    var imageURL: URL? = nil
    var width: CGFloat? = nil
    var height: CGFloat? = nil
    var cornerRadius: CGFloat = PosterMetrics.cornerRadius
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(\.zelefinSurfaces) private var surfaces

    var body: some View {
        let fittedWidth = width ?? PosterMetrics.portraitSize.width * sidebarLayout.scale
        let fittedHeight = height ?? PosterMetrics.portraitSize.height * sidebarLayout.scale
        let size = CGSize(width: fittedWidth, height: fittedHeight)
        let titleColor = imageURL == nil ? surfaces.content : Color.white
        ZStack(alignment: .bottomLeading) {
            if let imageURL {
                PosterImage(url: imageURL)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.78)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            } else {
                GenreCardBackdrop(palette: surfaces.genrePalette(for: title))
                    .overlay(alignment: .topTrailing) { monogram(in: size) }
                    .clipped()
            }
            VStack(alignment: .leading, spacing: size.width * 0.05) {
                Capsule(style: .continuous)
                    .fill(titleColor.opacity(0.85))
                    .frame(width: size.width * 0.16, height: max(2, size.width * 0.02))
                Text(title)
                    .font(.custom("Outfit", size: size.width * 0.17).weight(.black))
                    .foregroundStyle(titleColor)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                    .lineLimit(3)
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(size.width * 0.08)
        }
        .frame(width: fittedWidth, height: fittedHeight)
        .posterCard(cornerRadius: cornerRadius)
        .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityLabel(title)
    }

    /// The genre's initial, oversized and bleeding off the top corner, fading out before the title.
    @ViewBuilder
    private func monogram(in size: CGSize) -> some View {
        if let initial = title.first {
            Text(String(initial).uppercased())
                .font(.custom("Outfit", size: size.height * 0.72).weight(.black))
                .foregroundStyle(
                    LinearGradient(
                        // Light tone of the accent, not the glow: the glow is the card's own colour, so it vanished into it.
                        colors: [surfaces.content.opacity(0.42), surfaces.content.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .fixedSize()
                .offset(x: size.width * 0.12, y: -size.height * 0.22)
                .accessibilityHidden(true)
        }
    }
}
/// Fine film grain, tiled over genre art. Black and white specks at low alpha, so it reads as a
/// subtle texture in the gradient rather than a pattern. Generated once from a fixed seed.
private enum GenreGrain {
    static let image: UIImage = {
        let side = 128
        var state: UInt64 = 0x9E3779B97F4A7C15
        func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { ctx in
            for y in 0..<side * 2 {
                for x in 0..<side * 2 {
                    let r = next()
                    let alpha = Double(r & 0xFF) / 255 * 0.16
                    let tone: CGFloat = (r >> 8) & 1 == 0 ? 1 : 0
                    ctx.cgContext.setFillColor(gray: tone, alpha: alpha)
                    ctx.cgContext.fill(CGRect(x: CGFloat(x) / 2, y: CGFloat(y) / 2, width: 0.5, height: 0.5))
                }
            }
        }
    }()
}

/// Three-colour gradient in the accent hue with a subtle grain. Each genre gets its own palette and
/// either a linear or an off-centre elliptical radial gradient (`GenrePalette`). The radial version
/// is the original CSS `radial-gradient(150% 80% at 25% 75%, ...)` over a `base` fill.
struct GenreCardBackdrop: View {
    let palette: GenrePalette
    /// Strong enough that the accent glow reads on small genre cards.
    static let glowOpacity = 0.78

    /// Plain SwiftUI gradients, not a `Canvas`: on Intel Macs with AMD graphics the canvas renderer draws
    /// nothing, which left every card flat grey instead of accent-tinted.
    var body: some View {
        GeometryReader { proxy in
            gradient(in: proxy.size)
        }
        .background(palette.base)
        .overlay {
            Image(uiImage: GenreGrain.image)
                .resizable(resizingMode: .tile)
                .allowsHitTesting(false)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func gradient(in size: CGSize) -> some View {
        if size.width <= 0 || size.height <= 0 {
            Color.clear
        } else if palette.isLinear {
            // Glow at the start of the direction, through the mid colour, down to the base.
            let radians = palette.linearAngle * .pi / 180
            let direction = CGPoint(x: cos(radians), y: sin(radians))
            let half = (abs(direction.x) * size.width + abs(direction.y) * size.height) / 2
            LinearGradient(
                stops: [
                    .init(color: palette.glow.opacity(Self.glowOpacity), location: 0),
                    .init(color: palette.mid, location: 0.5),
                    .init(color: palette.base, location: 1)
                ],
                startPoint: UnitPoint(x: 0.5 - direction.x * half / size.width, y: 0.5 - direction.y * half / size.height),
                endPoint: UnitPoint(x: 0.5 + direction.x * half / size.width, y: 0.5 + direction.y * half / size.height)
            )
        } else {
            // A radial gradient is circular, so squash a taller one to make the 150% x 80% ellipse.
            let radiusX = size.width * 1.5
            let squash = size.height * 0.8 / radiusX
            let tall = size.height / squash
            RadialGradient(
                stops: [
                    .init(color: palette.glow.opacity(Self.glowOpacity), location: 0),
                    .init(color: palette.glow.opacity(Self.glowOpacity), location: 0.2),
                    .init(color: palette.mid, location: 0.6),
                    .init(color: palette.base, location: 1)
                ],
                center: UnitPoint(x: palette.radialCenter.x, y: palette.radialCenter.y),
                startRadius: 0,
                endRadius: radiusX
            )
            .frame(width: size.width, height: tall)
            .scaleEffect(x: 1, y: squash, anchor: .top)
            .frame(width: size.width, height: size.height, alignment: .top)
        }
    }
}

struct PosterWatchedMark: View {
    var size: CGFloat = 22 * PosterMetrics.badgeScale

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, Color.black.opacity(0.78))
            .font(.system(size: size, weight: .semibold))
            .shadow(color: .black.opacity(0.45), radius: 4, y: 1)
            .accessibilityHidden(true)
    }
}

/// A compact IMDb-style community-rating badge (★ 7.5) for a poster corner,
/// shown only when a title carries a rating on the 0–10 scale. Same visual
/// language as the quality badges.
struct PosterRatingBadge: View {
    let rating: Double

    /// The rating is only meaningful as a star score on the 0–10 scale; RT-style
    /// percentages (which can land in `communityRating`) are skipped rather than
    /// shown as a misleading "85.0".
    static func starScore(from rating: Double?) -> Double? {
        guard let rating, rating > 0, rating <= 10 else { return nil }
        return rating
    }

    private var text: String { String(format: "%.1f", rating) }

    var body: some View {
        let scale = PosterMetrics.badgeScale
        return HStack(spacing: 2 * scale) {
            Image(systemName: "star.fill")
                .font(.system(size: 8 * scale, weight: .bold))
                .foregroundStyle(.yellow)
            Text(text)
                .font(.system(size: 10 * scale, weight: .heavy))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 5 * scale)
        .padding(.vertical, 2.5 * scale)
        .background(.black.opacity(0.78), in: PosterMetrics.tagShape)
        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
        .accessibilityElement()
        .accessibilityLabel("Rated \(text) out of 10")
    }
}

struct PortraitPoster: View {
    let item: MediaItem
    let imageURL: URL?
    var rank: Int?
    var size: CGSize? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    @Environment(DownloadStore.self) private var downloads
    @Environment(SessionStore.self) private var session
    @AppStorage(PosterBadgePreferences.ratingKey) private var showsRating = true
    @AppStorage(PosterBadgePreferences.watchedKey) private var showsWatched = true
    @AppStorage(PosterBadgePreferences.qualityKey) private var showsQuality = true

    private var fittedSize: CGSize {
        size ?? PosterMetrics.portraitSize.scaled(by: sidebarLayout.scale)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            PosterImage(
                url: downloads.posterURL(
                    for: item,
                    account: session.session,
                    remote: downloads.preferredRemotePoster(
                        for: item,
                        account: session.session,
                        library: session.library,
                        fallback: imageURL
                    )
                )
            )
                .frame(width: fittedSize.width, height: fittedSize.height)
                .overlay {
                    DownloadCoverBadge(item: item)
                }
                .posterCard()
                .overlay(alignment: .bottomLeading) {
                    PosterQualityBadgeStack(item: item)
                }
                .overlay(alignment: .topLeading) {
                    if showsRating, rank == nil, let score = PosterRatingBadge.starScore(from: item.communityRating) {
                        PosterRatingBadge(rating: score)
                            .padding(6 * PosterMetrics.badgeScale)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .trailing, spacing: 4 * PosterMetrics.badgeScale) {
                        if showsWatched, item.isWatched {
                            PosterWatchedMark()
                        }
                        if showsRating, rank != nil, let score = PosterRatingBadge.starScore(from: item.communityRating) {
                            PosterRatingBadge(rating: score)
                        }
                    }
                    .padding(6 * PosterMetrics.badgeScale)
                }

            if let rank {
                Text("\(rank)")
                    .font(.system(size: 44 * sidebarLayout.scale, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.leading, 8)
                    .padding(.top, 4)
            }
        }
        .frame(width: fittedSize.width, alignment: .leading)
        .accessibilityLabel(accessibilityCaption)
    }

    private var accessibilityCaption: String {
        var parts = [item.name]
        if showsWatched, item.isWatched {
            parts.append("Watched")
        }
        if showsRating, let score = PosterRatingBadge.starScore(from: item.communityRating) {
            parts.append("Rated \(String(format: "%.1f", score)) out of 10")
        }
        if let download = downloads.coverMark(for: item, account: session.session).accessibilityCaption {
            parts.append(download)
        }
        if showsQuality {
            let quality = PosterQualityBadges.badges(for: item).map(\.accessibilityLabel)
            if !quality.isEmpty {
                parts.append(contentsOf: quality)
            }
        }
        return parts.joined(separator: ", ")
    }
}

struct FillingPortraitPoster: View {
    let item: MediaItem
    let imageURL: URL?
    var rank: Int? = nil

    var body: some View {
        FillingPosterCell { size in
            PortraitPoster(item: item, imageURL: imageURL, rank: rank, size: size)
        }
    }
}

struct CastMemberCard: View {
    let person: CreditPerson
    let imageURL: URL?
    var width: CGFloat? = nil
    @Environment(\.zelefinSidebarLayout) private var sidebarLayout
    #if os(tvOS)
    @Environment(\.isFocused) private var isFocused
    #endif

    private var photoSize: CGFloat {
        if let width { return width - 6 }
        return PosterMetrics.castPhotoSize * sidebarLayout.scale
    }

    private var cardWidth: CGFloat {
        #if os(tvOS)
        photoSize + 16
        #else
        photoSize + 6
        #endif
    }

    private var stackSpacing: CGFloat {
        #if os(tvOS)
        14
        #else
        8
        #endif
    }

    private var captionSpacing: CGFloat {
        #if os(tvOS)
        4
        #else
        2
        #endif
    }

    var body: some View {
        VStack(spacing: stackSpacing) {
            PosterImage(url: imageURL, aspectRatio: 1)
                .frame(width: photoSize, height: photoSize)
                .clipShape(Circle())
                #if os(tvOS)
                .overlay {
                    Circle()
                        .strokeBorder(LinearGradient.zelefinAccentFocus, lineWidth: isFocused ? 5 : 0)
                }
                .scaleEffect(isFocused ? 1.08 : 1)
                .animation(.easeOut(duration: 0.16), value: isFocused)
                #endif

            VStack(spacing: captionSpacing) {
                Text(person.name)
                    #if os(tvOS)
                    .font(.system(size: 24, weight: .semibold))
                    #else
                    .font(.caption.weight(.semibold))
                    #endif
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(person.roleLabel)
                    #if os(tvOS)
                    .font(.system(size: 20))
                    #else
                    .font(.caption2)
                    #endif
                    .foregroundStyle(.white.opacity(0.55))
                    #if os(tvOS)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    #else
                    .lineLimit(1)
                    #endif
            }
        }
        .frame(width: cardWidth)
        #if os(tvOS)
        .padding(.top, 8)
        .padding(.bottom, 4)
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(person.name), \(person.roleLabel)")
    }
}

struct TitleLogo: View {
    @Environment(SessionStore.self) private var session
    let item: MediaItem
    var maxHeight: CGFloat = 88
    var fallbackFont: Font = .title.weight(.bold)
    var alignment: Alignment = .center

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        let shown = image ?? session.library?.logoURL(for: item).flatMap { ArtworkCache.shared.image(for: $0) }
        Group {
            if let shown {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: maxHeight)
            } else if session.library?.logoURL(for: item) != nil, !failed {
                SkeletonBlock(width: maxHeight * 2.4, height: maxHeight * 0.6)
            } else {
                Text(item.name)
                    .font(fallbackFont)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(alignment == .leading ? .leading : .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
        .accessibilityLabel(item.name)
        .task(id: "\(item.id)-\(item.logoImageTag ?? "")-\(session.artworkRevision)") { await load() }
    }

    private func load() async {
        failed = false
        guard let url = session.library?.logoURL(for: item) else {
            image = nil
            return
        }
        if let cached = ArtworkCache.shared.image(for: url) {
            image = cached
            return
        }
        if let loaded = await ArtworkCache.shared.load(from: url) {
            guard !Task.isCancelled else { return }
            image = loaded
        } else {
            failed = true
        }
    }
}

struct RatingBadge: View {
    let rating: String

    var body: some View {
        Text(rating)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(.white, lineWidth: 1)
            }
            .accessibilityLabel(rating)
    }
}


/// Sharp hero art that fills its frame.
struct HeroArtwork: View {
    let url: URL?
    var placeholderURL: URL? = nil
    var size: CGSize? = nil
    @Environment(\.libraryArtworkRevision) private var artworkRevision
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let size, size.width > 1, size.height > 1 {
                layers(in: size)
            } else {
                GeometryReader { geo in
                    layers(in: geo.size)
                }
            }
        }
        .task(id: "\(url?.absoluteString ?? "")-\(placeholderURL?.absoluteString ?? "")-\(artworkRevision)") { await load() }
    }

    @ViewBuilder
    private func layers(in size: CGSize) -> some View {
        let shown = image
            ?? url.flatMap { ArtworkCache.shared.image(for: $0) }
            ?? placeholderURL.flatMap { ArtworkCache.shared.image(for: $0) }
        ZStack {
            if let shown {
                FillingImageView(image: shown)
                    .frame(width: size.width, height: size.height)
            } else if url != nil, !failed {
                SkeletonBlock(cornerRadius: 0)
            } else {
                Color.black
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    private func load() async {
        image = url.flatMap { ArtworkCache.shared.image(for: $0) }
        if image != nil { return }
        image = placeholderURL.flatMap { ArtworkCache.shared.image(for: $0) }
        failed = false
        guard let url else { return }
        let loaded = await ArtworkCache.shared.loadRetrying(from: url)
        guard !Task.isCancelled else { return }
        if let loaded {
            image = loaded
        } else {
            failed = true
        }
    }
}

extension View {
    /// Mirrors the hero under the sidebar frost — Apple's split-view / Liquid Glass treatment.
    /// iPhone has no sidebar; applying this there pulls the backdrop out of layout and
    /// stacks the Play control on the Home title.
    func zelefinHeroBackgroundExtension() -> some View {
        modifier(HeroBackgroundExtensionModifier())
    }
}

private struct HeroBackgroundExtensionModifier: ViewModifier {
    @Environment(\.tabBarPlacement) private var tabBarPlacement

    func body(content: Content) -> some View {
        if #available(iOS 26, tvOS 26, *), tabBarPlacement == .sidebar {
            content.backgroundExtensionEffect()
        } else {
            content
        }
    }
}

#if !os(tvOS)
private struct FeaturedHeroPagePan: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    var onPage: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isEnabled: isEnabled, onPage: onPage)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onPage = onPage
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        let translation = recognizer.translation(in: recognizer.view)
        if let delta = FeaturedHeroPaging.selectionDelta(
            translation: CGSize(width: translation.x, height: translation.y)
        ) {
            context.coordinator.onPage(delta)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var onPage: (Int) -> Void

        init(isEnabled: Bool, onPage: @escaping (Int) -> Void) {
            self.isEnabled = isEnabled
            self.onPage = onPage
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return FeaturedHeroPaging.shouldClaimPan(
                velocity: CGSize(width: velocity.x, height: velocity.y)
            )
        }
    }
}
#endif

struct FeaturedHero: View {
    let items: [MediaItem]
    let size: CGSize
    let imageURL: (MediaItem) -> URL?
    var onCurrentItemChange: ((MediaItem?) -> Void)? = nil

    @Environment(SessionStore.self) private var session
    @AppStorage(HomeArtworkBackdropPreferences.enabledKey) private var homeArtworkBackdrop = false
    @State private var selection: String?
    @State private var slideStartedAt = Date()
    @State private var playingItem: MediaItem?
    @State private var playbackError: String?
    @State private var pauseDwell = false
    @State private var detailItem: MediaItem?
    #if os(tvOS)
    @FocusState private var playFocused: Bool
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetId = AccentPreferences.defaultId
    #endif

    private static let dwell: TimeInterval = 6
    private static let dotSize: CGFloat = 7
    private static let pillWidth: CGFloat = 24

    private var slides: [MediaItem] {
        Array(items.prefix(8))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let item = currentSlide {
                slide(item)
            }

            if slides.count > 1 {
                TimelineView(.periodic(from: .now, by: 1 / 30)) { context in
                    heroPageDots(progress: slideProgress(at: context.date))
                }
                #if os(tvOS)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, TVHomeLayout.margin)
                .padding(.bottom, 44)
                #else
                .padding(.bottom, 14)
                #endif
            }
        }
        .frame(width: size.width, height: size.height)
        #if os(tvOS)
        .focusSection()
        .defaultFocus($playFocused, true)
        #endif
        .onAppear {
            if selection == nil {
                selection = slides.first?.id
            }
        }
        .task(id: "\(currentSlide?.id ?? "")-\(pauseDwell)") {
            guard !pauseDwell else { return }
            await dwellThenAdvance()
        }
        .onChange(of: currentSlide?.id) { _, _ in
            slideStartedAt = Date()
            onCurrentItemChange?(currentSlide)
        }
        .onAppear { onCurrentItemChange?(currentSlide) }
        #if os(tvOS)
        .modifier(TVFeaturedColor(url: currentSlide.flatMap { imageURL($0) }))
        #endif
        .navigationDestination(item: $detailItem) { item in
            ItemDetailView(item: item)
        }
        .presentsPlayerFromRoot($playingItem)
        .alert(AppLanguage.string("settings.playback", default: "Playback"), isPresented: Binding(
            get: { playbackError != nil },
            set: { if !$0 { playbackError = nil } }
        )) {
            Button(AppLanguage.string("common.ok", default: "OK"), role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
    }

    private var currentSlide: MediaItem? {
        slides.first(where: { $0.id == selection }) ?? slides.first
    }

    private func slideProgress(at date: Date) -> CGFloat {
        let elapsed = date.timeIntervalSince(slideStartedAt)
        return min(1, max(0, elapsed / Self.dwell))
    }

    private func heroPageDots(progress: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(slides) { item in
                let isActive = item.id == currentSlide?.id
                Capsule()
                    .fill(Color.white.opacity(0.38))
                    .frame(width: isActive ? Self.pillWidth : Self.dotSize, height: Self.dotSize)
                    .overlay(alignment: .leading) {
                        if isActive {
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(0, Self.pillWidth * progress), height: Self.dotSize)
                        }
                    }
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: currentSlide?.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLanguage.string("ui.featured_titles", default: "Featured titles"))
        .accessibilityValue(pageAccessibilityValue)
    }

    private var pageAccessibilityValue: String {
        guard let current = currentSlide, let index = slides.firstIndex(of: current) else { return "" }
        return "Slide \(index + 1) of \(slides.count)"
    }

    private func slide(_ item: MediaItem) -> some View {
        let artHeight = TitlePageBackdropPreferences.heroArtHeight(size.height, enabled: homeArtworkBackdrop)
        return ZStack(alignment: .bottom) {
            Color.clear
            #if os(tvOS)
            tvHeroCopy(item)
            #else
            featuredHeroCopy(item)
            #endif
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .background(alignment: .top) {
            ZStack {
                HeroArtwork(
                    url: imageURL(item),
                    placeholderURL: session.library?.primaryURL(for: item),
                    size: CGSize(width: size.width, height: artHeight)
                )

                LinearGradient(
                    colors: [.black.opacity(0.55), .clear],
                    startPoint: .top,
                    endPoint: .center
                )

                TitleHeroBottomFade(enabled: homeArtworkBackdrop)

                #if os(tvOS)
                // Copy sits on the left, so darken that side for legibility.
                LinearGradient(
                    colors: [.black.opacity(0.8), .black.opacity(0.35), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                #endif
            }
            .frame(width: size.width, height: artHeight)
            .titleHeroArtworkBlend(enabled: homeArtworkBackdrop)
            .zelefinHeroBackgroundExtension()
            .contentShape(Rectangle())
            #if os(tvOS)
            .allowsHitTesting(false)
            #else
            .onTapGesture {
                detailItem = item
            }
            .gesture(
                FeaturedHeroPagePan(isEnabled: slides.count > 1) { delta in
                    moveSelection(by: delta)
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(item.name)
            .accessibilityHint("Opens details")
            .accessibilityAction(.default) {
                detailItem = item
            }
            #endif
        }
    }

    #if !os(tvOS)
    private func featuredHeroCopy(_ item: MediaItem) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 5) {
                TitleLogo(item: item, maxHeight: heroLogoHeight)
                    .frame(maxWidth: heroLogoWidth)

                HStack(spacing: 8) {
                    Text(item.heroMetadataLine)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let rating = item.officialRating, !rating.isEmpty {
                        RatingBadge(rating: rating)
                    }
                }
            }
            .allowsHitTesting(false)

            HStack(spacing: 12) {
                Button {
                    play(item)
                } label: {
                    Label(AppLanguage.string("common.play", default: "Play"), systemImage: "play.fill")
                        .font(.headline.weight(.semibold))
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 13)
                        .background(Color.white, in: Capsule())
                }
                .zelefinPosterButton()
                .accessibilityLabel(AppLanguage.string("common.play", default: "Play"))

                PlaybackQueueOverflowButton(
                    item: item,
                    context: .featured,
                    onPlay: { play(item) },
                    usesHeroChrome: true,
                    onMenuVisibilityChange: { pauseDwell = $0 }
                )
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 56)
    }
    #endif

    #if os(tvOS)
    /// Apple TV hero copy sits on the home margin, left aligned, with Play and More Info beneath it.
    private func tvHeroCopy(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            TitleLogo(item: item, maxHeight: heroLogoHeight, alignment: .leading)
                .frame(width: heroLogoWidth, alignment: .leading)
                .allowsHitTesting(false)

            HStack(spacing: 12) {
                Text(item.heroMetadataLine)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                if let rating = item.officialRating, !rating.isEmpty {
                    RatingBadge(rating: rating)
                }
            }
            .allowsHitTesting(false)

            if let overview = item.overview, !overview.isEmpty {
                SpoilerOverview(item: item) {
                    Text(overview)
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(3)
                        .frame(width: 860, alignment: .leading)
                }
                .frame(width: 860, alignment: .leading)
            }

            HStack(spacing: 16) {
                TVResumePlayButton(item: item, focused: $playFocused, onExpandedChange: { pauseDwell = $0 }) {
                    play($0)
                } label: {
                    TVPlayLabel(item: item)
                }

                // Out of the way while Play is offering Resume or Start Over.
                if !pauseDwell {
                    Button {
                        detailItem = item
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 26, weight: .semibold))
                            .frame(width: 64, height: 64)
                            .modifier(TVAccentPill(washed: true))
                    }
                    .buttonStyle(TVPlainButtonStyle())
                    .focusEffectDisabled()
                    .accessibilityLabel(AppLanguage.string("common.more_info", default: "More Info"))
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, TVHomeLayout.margin)
        .padding(.bottom, 92)
    }
    #endif

    private var heroLogoHeight: CGFloat {
        #if os(tvOS)
        140
        #else
        92
        #endif
    }

    private var heroLogoWidth: CGFloat {
        #if os(tvOS)
        520
        #else
        300
        #endif
    }

    private func moveSelection(by delta: Int) {
        let ids = slides.map(\.id)
        guard ids.count > 1 else { return }
        let current = selection ?? ids[0]
        let index = ids.firstIndex(of: current) ?? 0
        let next = ids[(index + delta + ids.count) % ids.count]
        withAnimation(.easeInOut(duration: 0.35)) {
            selection = next
        }
    }

    private func dwellThenAdvance() async {
        guard slides.count > 1 else { return }
        if selection == nil {
            selection = slides.first?.id
        }
        slideStartedAt = Date()
        try? await Task.sleep(for: .seconds(Self.dwell))
        guard !Task.isCancelled else { return }
        moveSelection(by: 1)
    }

    private func play(_ item: MediaItem) {
        if session.playIfSyncPlay(item) { return }
        playingItem = item
    }
}

extension View {
    /// Circular Liquid Glass bezel so content (the avatar) sits inside the ring, not over it.
    @ViewBuilder
    func zelefinLiquidGlassCircle(interactive: Bool = true) -> some View {
        if #available(iOS 26, tvOS 26, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: Circle())
        } else {
            self
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.32), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
        }
    }

    @ViewBuilder
    func zelefinLiquidGlassCapsule(interactive: Bool = true) -> some View {
        if #available(iOS 26, tvOS 26, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule(style: .continuous))
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                }
        }
    }

    /// Liquid Glass card for title-page panels such as About, ratings, and facts.
    @ViewBuilder
    func zelefinLiquidGlassCard(cornerRadius: CGFloat, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26, tvOS 26, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape.strokeBorder(.white.opacity(0.22), lineWidth: 0.8)
                }
        }
    }

    func zelefinPageChrome(_ title: String) -> some View {
        #if os(tvOS)
        self.navigationTitle(title)
        #else
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PageHeaderProfileButton()
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        #endif
    }

    @ViewBuilder
    func zelefinScrollEdgeBlur() -> some View {
        if #available(iOS 26, tvOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    @ViewBuilder
    func zelefinScrollEdgeHidden() -> some View {
        if #available(iOS 26, tvOS 26, *) {
            self.scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }

    /// Stops the rubber band at the bottom edge only. `tabBarMinimizeBehavior(.onScrollDown)`
    /// reads the bounce back from the bottom as an upward scroll and re-expands the dock.
    /// The top edge keeps its bounce so pull to refresh still works.
    func zelefinPinnedBottomEdge() -> some View {
        background(BottomEdgePin().allowsHitTesting(false))
    }

    func zelefinHeaderScrollVisibility(_ isVisible: Binding<Bool>) -> some View {
        modifier(HeaderScrollVisibilityModifier(isVisible: isVisible))
    }

    func zelefinLibraryListRow() -> some View {
        #if os(tvOS)
        self.listRowBackground(Color.black)
        #else
        self
            .listRowBackground(Color.black)
            .listRowSeparatorTint(Color.white.opacity(0.16))
        #endif
    }
}

extension Color {
    /// Behind every page. The Apple TV app on the Mac sits on a dark gray rather than black; on iPhone
    /// and iPad it's black.
    static let zelefinPage: Color = {
        #if targetEnvironment(macCatalyst)
        Color(red: 27 / 255, green: 28 / 255, blue: 30 / 255)
        #else
        .black
        #endif
    }()
}

/// Closes a sheet or screen: an X, never the word.
struct CloseButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
        }
        .accessibilityLabel(AppLanguage.string("common.close", default: "Close"))
    }
}

enum ZelefinPillMetrics {
    #if targetEnvironment(macCatalyst)
    /// The Mac's search pill height, so back, filter, and search controls share one row size.
    static let height: CGFloat = 34
    static let iconSegmentWidth: CGFloat = 38
    static let dividerHeight: CGFloat = 16
    static let iconPointSize: CGFloat = 13
    static let iconFrame: CGFloat = 18
    #else
    static let height: CGFloat = 45
    static let iconSegmentWidth: CGFloat = 46
    static let dividerHeight: CGFloat = 20
    static let iconPointSize: CGFloat = 17
    static let iconFrame: CGFloat = 22
    #endif
}

struct ZelefinGlassPillCluster<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) {
            content
        }
        .frame(height: ZelefinPillMetrics.height)
        .background {
            Color.clear
                .zelefinLiquidGlassCapsule(interactive: false)
        }
        .imageScale(.medium)
        .controlSize(.regular)
        .tint(.white)
        .accessibilityElement(children: .contain)
    }
}

struct ZelefinGlassPillDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.28))
            .frame(width: 1, height: ZelefinPillMetrics.dividerHeight)
            .allowsHitTesting(false)
    }
}

struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enablePopGesture()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            enablePopGesture()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }

        private func enablePopGesture() {
            #if !os(tvOS)
            guard let navigationController, let pop = navigationController.interactivePopGestureRecognizer else { return }
            pop.isEnabled = navigationController.viewControllers.count > 1
            pop.delegate = self
            #endif
        }
    }
}

#if os(tvOS)
/// A NavigationStack push still reserves the top overscan / nav chrome on Apple TV.
/// Home is a root page so it never pays that tax; hero detail pages clear it so their
/// artwork meets the same top edge.
struct TVHeroEdgeBleed: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        Controller()
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.clearChrome()
    }

    final class Controller: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            clearChrome()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            clearChrome()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            clearChrome()
        }

        func clearChrome() {
            if let navigationController {
                navigationController.setNavigationBarHidden(true, animated: false)
                navigationController.additionalSafeAreaInsets.top = 0
            }
            var node: UIViewController? = self
            while let current = node {
                current.additionalSafeAreaInsets.top = 0
                node = current.parent
            }
        }
    }
}
#endif

enum RootPageChrome {
    static let hideAfter: CGFloat = 20
    static let headerRowHeight: CGFloat = 59
    /// Space the iPad floating top tab bar occupies below the status bar.
    static let padTopTabBarClearance: CGFloat = 62
    /// Where the floating tab bar's centre line sits below the status bar, when it can't be measured.
    static let padTabBarCenterBelowStatusBar: CGFloat = 30

    static func showsTitle(idiom: UIUserInterfaceIdiom) -> Bool {
        idiom == .phone
    }

    @MainActor
    static var showsTitle: Bool {
        showsTitle(idiom: UIDevice.current.userInterfaceIdiom)
    }

    static func headerVisible(
        offset: CGFloat,
        previousOffset: CGFloat,
        wasVisible: Bool,
        distanceFromBottom: CGFloat = .greatestFiniteMagnitude
    ) -> Bool {
        if offset <= hideAfter { return true }
        let delta = offset - previousOffset
        if delta > 2 { return false }
        // A bottom bounce moves the offset upward without the user scrolling up.
        if delta < -2, distanceFromBottom > 24 { return true }
        return wasVisible
    }

    static func distanceFromBottom(_ geometry: ScrollGeometry) -> CGFloat {
        let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height - geometry.contentInsets.bottom
        return geometry.contentSize.height - visibleBottom
    }

    /// Lift a safe-area overlay into the iPad top tab bar row, matching Home.
    static func padTabBarLift(usesPadTopChrome: Bool, isSidebarVisible: Bool) -> CGFloat {
        guard usesPadTopChrome, !isSidebarVisible else { return 0 }
        return -padTopTabBarClearance
    }

    /// Room to add when a page starts underneath the tab bar. Zero when the safe area already clears it.
    static func missingTabBarClearance(pageTop: CGFloat, tabBarBottom: CGFloat, statusBarHeight: CGFloat) -> CGFloat {
        guard pageTop < tabBarBottom - 4 else { return 0 }
        return max(tabBarBottom + 4, statusBarHeight + padTopTabBarClearance) - pageTop
    }

    /// iPad's floating tab bar and UINavigationBar wrap leading/trailing items onto a
    /// second row when a pushed page shows the system bar. Overlay those controls instead.
    @MainActor
    static var usesOverlayPushedBar: Bool {
        UIDevice.current.userInterfaceIdiom.isLargeScreen
    }

    static func pushedOverlayTopPadding(
        contentIgnoresTopSafeArea: Bool,
        statusBarHeight: CGFloat
    ) -> CGFloat {
        contentIgnoresTopSafeArea ? statusBarHeight + 4 : 4
    }

    static func pushedOverlayLift(
        contentIgnoresTopSafeArea: Bool,
        usesPadTopChrome: Bool,
        isSidebarVisible: Bool
    ) -> CGFloat {
        guard !contentIgnoresTopSafeArea else { return 0 }
        return padTabBarLift(usesPadTopChrome: usesPadTopChrome, isSidebarVisible: isSidebarVisible)
    }
}

enum BottomEdgeClamp {
    /// Bounce stays on in the top half of the page (pull to refresh) and turns off in the
    /// bottom half, so UIKit stops at the bottom edge itself. Snapping the offset back after an
    /// overscroll still showed the tab bar an upward scroll and re-expanded it.
    static func shouldBounce(
        offsetY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat,
        insetTop: CGFloat,
        insetBottom: CGFloat
    ) -> Bool {
        let minOffset = -insetTop
        let maxOffset = contentHeight + insetBottom - viewportHeight
        guard maxOffset > minOffset else { return true }
        return offsetY < (minOffset + maxOffset) / 2
    }
}

/// Finds the vertical scroll view it sits behind (same frame) and pins its bottom edge.
private struct BottomEdgePin: UIViewRepresentable {
    func makeUIView(context: Context) -> BottomEdgePinView {
        BottomEdgePinView()
    }

    func updateUIView(_ uiView: BottomEdgePinView, context: Context) {}
}

final class BottomEdgePinView: UIView {
    private weak var scrollView: UIScrollView?
    private var observation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The size the last search ran at. Layout runs constantly, and searching the window each time
    /// is too slow on a page full of posters.
    private var searchedSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard scrollView == nil, bounds.size != searchedSize else { return }
        searchedSize = bounds.size
        attachIfNeeded(retriesLeft: 0)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            observation = nil
            scrollView = nil
        } else {
            DispatchQueue.main.async { [weak self] in self?.attachIfNeeded() }
        }
    }

    private func attachIfNeeded(retriesLeft: Int = 6) {
        guard scrollView == nil, let window, bounds.width > 1, bounds.height > 1 else { return }
        let target = convert(bounds, to: window)
        // Each level only searches the branches the level below didn't, so the window is walked once.
        var searched: UIView = self
        var ancestor = superview
        while let view = ancestor {
            if let scroll = view as? UIScrollView, Self.matches(scroll.convert(scroll.bounds, to: window), target) {
                attach(scroll)
                return
            }
            for subview in view.subviews where subview !== searched {
                if let scroll = subview as? UIScrollView, Self.matches(scroll.convert(scroll.bounds, to: window), target) {
                    attach(scroll)
                    return
                }
                if let match = Self.scrollView(in: subview, matching: target, window: window) {
                    attach(match)
                    return
                }
            }
            searched = view
            ancestor = view.superview
        }
        // The scroll view can appear after this view does, once a loading state clears.
        guard retriesLeft > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.attachIfNeeded(retriesLeft: retriesLeft - 1)
        }
    }

    private func attach(_ scrollView: UIScrollView) {
        self.scrollView = scrollView
        observation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { scrollView, _ in
            MainActor.assumeIsolated {
                let bounce = BottomEdgeClamp.shouldBounce(
                    offsetY: scrollView.contentOffset.y,
                    contentHeight: scrollView.contentSize.height,
                    viewportHeight: scrollView.bounds.height,
                    insetTop: scrollView.adjustedContentInset.top,
                    insetBottom: scrollView.adjustedContentInset.bottom
                )
                if scrollView.bounces != bounce {
                    scrollView.bounces = bounce
                }
            }
        }
    }

    private static func scrollView(in root: UIView, matching target: CGRect, window: UIWindow) -> UIScrollView? {
        for subview in root.subviews {
            if let scroll = subview as? UIScrollView,
               Self.matches(scroll.convert(scroll.bounds, to: window), target) {
                return scroll
            }
            if let nested = scrollView(in: subview, matching: target, window: window) {
                return nested
            }
        }
        return nil
    }

    private static func matches(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) < 2 && abs(lhs.width - rhs.width) < 2
            && abs(lhs.minY - rhs.minY) < 2 && abs(lhs.height - rhs.height) < 2
    }
}

private struct HeaderScrollVisibilityModifier: ViewModifier {
    @Binding var isVisible: Bool

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ScrollSample.self, of: { geometry in
                ScrollSample(
                    offset: geometry.contentOffset.y + geometry.contentInsets.top,
                    distanceFromBottom: RootPageChrome.distanceFromBottom(geometry)
                )
            }) { oldValue, newValue in
                let next = RootPageChrome.headerVisible(
                    offset: max(0, newValue.offset),
                    previousOffset: max(0, oldValue.offset),
                    wasVisible: isVisible,
                    distanceFromBottom: newValue.distanceFromBottom
                )
                guard next != isVisible else { return }
                withAnimation(.smooth(duration: 0.22)) {
                    isVisible = next
                }
            }
    }
}

/// The top-right profile button. The iPad sidebar and the Mac's permanent sidebar carry their own,
/// and so does the Apple TV dock.
enum PageProfileButton {
    static func shows(tabBarPlacement: TabBarPlacement?) -> Bool {
        #if targetEnvironment(macCatalyst) || os(tvOS)
        false
        #else
        tabBarPlacement != .sidebar
        #endif
    }
}

private struct PageHeaderProfileButton: View {
    @Environment(\.tabBarPlacement) private var tabBarPlacement

    var body: some View {
        if PageProfileButton.shows(tabBarPlacement: tabBarPlacement) {
            ProfileMenu()
        }
    }
}

enum ScreenInsets {
    /// Live status bar height from the scene; 24 (iPad) before a scene is attached.
    @MainActor
    static var statusBar: CGFloat {
        #if os(tvOS)
        return 0
        #else
        for scene in UIApplication.shared.connectedScenes {
            if let height = (scene as? UIWindowScene)?.statusBarManager?.statusBarFrame.height, height > 0 {
                return height
            }
        }
        return 24
        #endif
    }

    @MainActor
    static var top: CGFloat {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let window = windowScene.windows.first(where: \.isKeyWindow) ?? windowScene.windows.first {
                return window.safeAreaInsets.top
            }
        }
        return 59
    }
}

struct ScrollSample: Equatable {
    var offset: CGFloat
    var distanceFromBottom: CGFloat
}

enum ZelefinMotion {
    static let sidebarChrome: Animation = .smooth(duration: 0.38)
}

struct ZelefinSidebarLayout: Equatable {
    var scale: CGFloat
    var contentWidth: CGFloat
    var expandedWidth: CGFloat

    static let identity = ZelefinSidebarLayout(scale: 1, contentWidth: 0, expandedWidth: 0)

    /// Extra width the sidebar stole from the content column.
    var leadingBleed: CGFloat {
        guard expandedWidth > 1, contentWidth > 1 else { return 0 }
        return max(0, expandedWidth - contentWidth)
    }
}

enum SidebarLayoutMetrics {
    static func scale(contentWidth: CGFloat, expandedWidth: CGFloat) -> CGFloat {
        guard expandedWidth > 1, contentWidth > 1 else { return 1 }
        let raw = contentWidth / expandedWidth
        if raw > 0.98 { return 1 }
        return min(1, max(0.55, raw))
    }

    static func expandedWidth(
        currentWidth: CGFloat,
        previousExpandedWidth: CGFloat,
        isSidebarVisible: Bool
    ) -> CGFloat {
        if currentWidth < 1 { return previousExpandedWidth }
        if !isSidebarVisible { return currentWidth }
        if previousExpandedWidth < 1 { return currentWidth }
        return previousExpandedWidth
    }
}

/// Detail-page rows on the Mac fit a set number of cards to the visible width (five episodes or trailers,
/// eight posters, as in the TV app); the rest scroll sideways. iPhone and iPad keep their fixed sizes.
enum DetailRowLayout {
    static var inset: CGFloat {
        #if os(tvOS)
        TVHomeLayout.margin
        #else
        16
        #endif
    }

    static var spacing: CGFloat { PosterGridLayout.columnSpacing }

    static func cardWidth(fitting count: Int, in contentWidth: CGFloat) -> CGFloat? {
        #if targetEnvironment(macCatalyst)
        guard contentWidth > 1, count > 0 else { return nil }
        let inner = contentWidth - inset * 2 - spacing * CGFloat(count - 1)
        return max(60, (inner / CGFloat(count)).rounded(.down))
        #else
        nil
        #endif
    }
}

enum PosterGridLayout {
    static var horizontalInset: CGFloat {
        #if os(tvOS)
        48
        #else
        16
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// The TV app's library grid on the Mac: posters at least 240 pt wide, six across a full-screen window.
    static let macPosterWidth: CGFloat = 240
    static let macSpacing: CGFloat = 20
    #endif

    static var columnSpacing: CGFloat {
        #if targetEnvironment(macCatalyst)
        macSpacing
        #else
        PosterMetrics.rowSpacing
        #endif
    }

    /// Vertical spacing between poster grid rows. Apple TV matches it to the column
    /// spacing so the grid breathes evenly; other platforms keep their tighter rows.
    static var gridRowSpacing: CGFloat {
        #if os(tvOS)
        columnSpacing
        #else
        20
        #endif
    }

    /// Padding around a pushed poster grid. Apple TV pages run from the dock to the
    /// screen's right edge, so their grids align on Home's margin instead of the inset.
    static var pushedGridInsets: EdgeInsets {
        #if os(tvOS)
        EdgeInsets(top: 24, leading: TVHomeLayout.margin, bottom: 48, trailing: TVHomeLayout.margin)
        #else
        EdgeInsets(top: horizontalInset, leading: horizontalInset, bottom: horizontalInset, trailing: horizontalInset)
        #endif
    }

    static func columnCount(expandedWidth: CGFloat) -> Int {
        let inner = max(expandedWidth - horizontalInset * 2, PosterMetrics.portraitSize.width)
        let cell = PosterMetrics.portraitSize.width + PosterMetrics.rowSpacing
        return max(3, Int((inner + PosterMetrics.rowSpacing) / cell))
    }

    /// The width grids size themselves against: the measured page when there is one. Apple TV
    /// pages carried no measured layout, so they fell back to a phone width and every catalog
    /// grid clamped to its three-column minimum with posters stretched across the TV.
    @MainActor
    static func resolvedWidth(for layout: ZelefinSidebarLayout) -> CGFloat {
        if layout.expandedWidth > 1 {
            return layout.expandedWidth
        }
        if layout.contentWidth > 1 {
            return layout.contentWidth
        }
        #if os(tvOS)
        return UIScreen.main.bounds.width
        #else
        return 390
        #endif
    }

    @MainActor
    static func columns(for layout: ZelefinSidebarLayout) -> [GridItem] {
        #if targetEnvironment(macCatalyst)
        // Adaptive columns size from the grid's own width, so a page opened from another page gets
        // the same grid as Movies and Shows even without the measured layout.
        return [GridItem(.adaptive(minimum: macPosterWidth), spacing: macSpacing)]
        #else
        #if os(tvOS)
        // Adaptive, like the Mac: the dock and page margins vary, so the grid fits as many
        // ~230 pt posters as its own width holds (six across beside the side dock) instead
        // of a fixed count sized from an assumed width.
        return [GridItem(.adaptive(minimum: 228), spacing: columnSpacing)]
        #else
        let count = columnCount(expandedWidth: resolvedWidth(for: layout))
        return Array(repeating: GridItem(.flexible(), spacing: columnSpacing), count: count)
        #endif
        #endif
    }

    static func landscapeColumnCount(expandedWidth: CGFloat) -> Int {
        let inner = max(expandedWidth - horizontalInset * 2, PosterMetrics.landscapeSize.width)
        let cell = PosterMetrics.landscapeSize.width + PosterMetrics.rowSpacing
        return max(1, Int((inner + PosterMetrics.rowSpacing) / cell))
    }

    @MainActor
    static func landscapeColumns(for layout: ZelefinSidebarLayout) -> [GridItem] {
        let count = landscapeColumnCount(expandedWidth: resolvedWidth(for: layout))
        return Array(repeating: GridItem(.flexible(), spacing: PosterMetrics.rowSpacing), count: count)
    }

    static func squareColumnCount(expandedWidth: CGFloat) -> Int {
        let size: CGFloat = 152
        let inner = max(expandedWidth - horizontalInset * 2, size)
        let cell = size + PosterMetrics.rowSpacing
        return max(2, Int((inner + PosterMetrics.rowSpacing) / cell))
    }

    @MainActor
    static func squareColumns(for layout: ZelefinSidebarLayout) -> [GridItem] {
        let count = squareColumnCount(expandedWidth: resolvedWidth(for: layout))
        return Array(repeating: GridItem(.flexible(), spacing: 18), count: count)
    }
}

private struct ZelefinSidebarLayoutKey: EnvironmentKey {
    static let defaultValue = ZelefinSidebarLayout.identity
}

private struct LibraryArtworkRevisionKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var zelefinSidebarLayout: ZelefinSidebarLayout {
        get { self[ZelefinSidebarLayoutKey.self] }
        set { self[ZelefinSidebarLayoutKey.self] = newValue }
    }

    var libraryArtworkRevision: Int {
        get { self[LibraryArtworkRevisionKey.self] }
        set { self[LibraryArtworkRevisionKey.self] = newValue }
    }
}

extension View {
    func zelefinSidebarLayout() -> some View {
        modifier(SidebarLayoutModifier())
    }

    /// Poster and shelf buttons. The plain style on Apple TV paints a white platter, and the card style draws no ring the remote can follow.
    /// Pass `cornerRadius` when the label uses a non-default squircle so the focus ring matches.
    @ViewBuilder
    /// For a line of text that is a link ("Directed by …", a shelf's title): no focus box on any platform. On Apple TV
    /// focus just lifts and brightens the words.
    func zelefinTextLinkButton() -> some View {
        #if os(tvOS)
        self
            .buttonStyle(TVTextLinkButtonStyle())
            .focusEffectDisabled()
        #else
        self
            .buttonStyle(.plain)
            .focusEffectDisabled()
        #endif
    }

    /// Cast portraits: the Apple TV ring stays on the circle, not a square around the name.
    func zelefinCastButton() -> some View {
        #if os(tvOS)
        self
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
        #else
        self.buttonStyle(.plain)
        #endif
    }

    /// `artworkAspect` keeps the Apple TV focus ring on the picture of a card with text below it.
    func zelefinPosterButton(cornerRadius: CGFloat = PosterMetrics.cornerRadius, artworkAspect: CGFloat? = nil) -> some View {
        #if os(tvOS)
        self
            .buttonStyle(TVPosterButtonStyle(cornerRadius: cornerRadius, artworkAspect: artworkAspect))
            .focusEffectDisabled()
        #else
        self.buttonStyle(.plain)
        #endif
    }
}

#if os(tvOS)
private struct TVPosterButtonBody: View {
    let configuration: ButtonStyleConfiguration
    var cornerRadius: CGFloat
    var artworkAspect: CGFloat?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.zelefinArtworkLocked) private var artworkLocked

    var body: some View {
        configuration.label
            .overlayPreferenceValue(ArtworkColorKey.self) { hex in
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                let width: CGFloat = isFocused ? 5 : 0
                // With Match Artwork the ring takes the poster's own color.
                Group {
                    if let own = hex.flatMap({ AccentPreferences.color(fromHex: $0) }) {
                        shape.strokeBorder(own, lineWidth: width)
                            .modifier(TVFollowArtwork(hex: hex, focused: isFocused && !artworkLocked))
                    } else {
                        shape.strokeBorder(LinearGradient.zelefinAccentFocus, lineWidth: width)
                    }
                }
                // Only cards with text under the picture pass an aspect. A nil ratio makes
                // SwiftUI use the shape's ideal square, which insets the ring on every poster.
                .modifier(TVPosterFocusArtworkFit(aspect: artworkAspect))
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

private struct TVTextLinkButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .opacity(isFocused ? 1 : 0.72)
            .scaleEffect(isFocused ? 1.08 : 1, anchor: .leading)
            .shadow(color: .white.opacity(isFocused ? 0.35 : 0), radius: 12)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct TVTextLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVTextLinkButtonBody(configuration: configuration)
    }
}

struct TVPosterButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = PosterMetrics.cornerRadius
    var artworkAspect: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        TVPosterButtonBody(configuration: configuration, cornerRadius: cornerRadius, artworkAspect: artworkAspect)
    }
}

/// Pins the focus ring to a 16:9 still when the card's label also includes title text.
private struct TVPosterFocusArtworkFit: ViewModifier {
    var aspect: CGFloat?

    func body(content: Content) -> some View {
        if let aspect {
            content
                .aspectRatio(aspect, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            content
        }
    }
}
#endif

private struct SidebarLayoutModifier: ViewModifier {
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @State private var contentWidth: CGFloat = 0
    @State private var expandedWidth: CGFloat = 0

    private var isSidebarVisible: Bool {
        tabBarPlacement == .sidebar
    }

    private var layout: ZelefinSidebarLayout {
        ZelefinSidebarLayout(
            scale: SidebarLayoutMetrics.scale(contentWidth: contentWidth, expandedWidth: expandedWidth),
            contentWidth: contentWidth,
            expandedWidth: expandedWidth
        )
    }

    func body(content: Content) -> some View {
        content
            .environment(\.zelefinSidebarLayout, layout)
            #if !os(tvOS)
            .geometryGroup()
            #endif
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            #if !os(tvOS)
            .animation(ZelefinMotion.sidebarChrome, value: layout)
            .animation(ZelefinMotion.sidebarChrome, value: tabBarPlacement)
            #endif
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                updateWidths(width)
            }
    }

    private func updateWidths(_ width: CGFloat) {
        let nextExpanded = SidebarLayoutMetrics.expandedWidth(
            currentWidth: width,
            previousExpandedWidth: expandedWidth,
            isSidebarVisible: isSidebarVisible
        )
        let shouldAnimate = expandedWidth > 1 && abs(width - contentWidth) > 2
        let apply = {
            contentWidth = width
            expandedWidth = nextExpanded
        }
        if shouldAnimate {
            withAnimation(ZelefinMotion.sidebarChrome, apply)
        } else {
            apply()
        }
    }
}

struct FillingPosterCell<Content: View>: View {
    var aspectRatio: CGFloat = 2 / 3
    @ViewBuilder var content: (CGSize) -> Content

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    content(geo.size)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            // The `Color.clear` base has no hit area, so without this only the opaque pixels of the
            // card are tappable (the label row, padding, and rounded-corner gaps are dead). Make the
            // whole cell tappable so a NavigationLink/Button wrapping it opens from anywhere on the card.
            .contentShape(Rectangle())
    }
}

/// Trailing profile control for root tabs. iPhone also shows the tab title on this row.
struct FloatingPageHeader<Accessory: View, Center: View>: View {
    var title: String = ""
    var isVisible: Bool = true
    /// Home draws from the screen top. Other tabs sit in the content safe area and
    /// need this lift so the profile lands in the iPad top tab bar row.
    var liftsIntoPadTabBar: Bool = false
    var accessory: Accessory
    var center: Center
    @Environment(\.tabBarPlacement) private var tabBarPlacement

    init(
        title: String = "",
        isVisible: Bool = true,
        liftsIntoPadTabBar: Bool = false,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder center: () -> Center
    ) {
        self.title = title
        self.isVisible = isVisible
        self.liftsIntoPadTabBar = liftsIntoPadTabBar
        self.accessory = accessory()
        self.center = center()
    }

    private var showsTitle: Bool {
        RootPageChrome.showsTitle && !title.isEmpty
    }

    private var showsProfile: Bool {
        PageProfileButton.shows(tabBarPlacement: tabBarPlacement)
    }

    private var showsCenter: Bool {
        Center.self != EmptyView.self
    }

    private var padTabBarLift: CGFloat {
        if centersOnPadTabBar { return 0 }
        return RootPageChrome.padTabBarLift(
            usesPadTopChrome: liftsIntoPadTabBar && UIDevice.current.userInterfaceIdiom == .pad,
            isSidebarVisible: tabBarPlacement == .sidebar
        )
    }

    /// iPad sits the profile and page buttons on the floating tab bar itself rather than a fixed
    /// lift from the safe area, which landed the avatar too high when navigation shifted that inset.
    private var centersOnPadTabBar: Bool {
        RootPageChrome.usesOverlayPushedBar && tabBarPlacement != .sidebar
    }

    var body: some View {
        if showsTitle || showsProfile || Accessory.self != EmptyView.self || showsCenter {
            HStack(spacing: 12) {
                if showsTitle {
                    Text(title)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                accessory
                if showsProfile {
                    ProfileMenu(diameter: 45)
                }
            }
            .frame(minHeight: showsCenter ? 45 : nil)
            .overlay {
                center
            }
            .padding(.horizontal, 16)
            .padding(.top, centersOnPadTabBar ? 0 : 4)
            .padding(.bottom, 10)
            .opacity(isVisible ? 1 : 0)
            .offset(y: isVisible ? padTabBarLift : padTabBarLift - 18)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
            .modifier(PadTabBarRowAlignment(isActive: centersOnPadTabBar))
            .transition(.opacity.combined(with: .scale(scale: 0.86)))
            .animation(ZelefinMotion.sidebarChrome, value: tabBarPlacement)
        }
    }
}

extension FloatingPageHeader where Center == EmptyView {
    init(
        title: String = "",
        isVisible: Bool = true,
        liftsIntoPadTabBar: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.init(
            title: title,
            isVisible: isVisible,
            liftsIntoPadTabBar: liftsIntoPadTabBar,
            accessory: accessory,
            center: { EmptyView() }
        )
    }
}

extension FloatingPageHeader where Accessory == EmptyView, Center == EmptyView {
    init(title: String = "", isVisible: Bool = true, liftsIntoPadTabBar: Bool = false) {
        self.init(title: title, isVisible: isVisible, liftsIntoPadTabBar: liftsIntoPadTabBar) {
            EmptyView()
        }
    }
}

struct ZelefinPadBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            #if targetEnvironment(macCatalyst)
            ZelefinLog.info("Titlebar", "Back button fired")
            #endif
            dismiss()
        } label: {
            Image(systemName: "chevron.backward")
                .font(.system(size: ZelefinPillMetrics.iconPointSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: ZelefinPillMetrics.height, height: ZelefinPillMetrics.height)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .zelefinLiquidGlassCircle()
        .accessibilityLabel(AppLanguage.string("common.back", default: "Back"))
    }
}

struct ZelefinPadPushedChrome<Trailing: View>: View {
    var contentIgnoresTopSafeArea: Bool
    var isVisible: Bool = true
    /// Changes whenever the page's layout does, so the row re-measures the tab bar.
    var layoutKey: CGSize = .zero
    @ViewBuilder var trailing: Trailing
    @Environment(\.tabBarPlacement) private var tabBarPlacement

    /// iPad sits the row on the floating tab bar's centre line. A pushed page's safe area does not
    /// carry the tab bar the way a root tab's does, and the window inset was read once and guessed
    /// before the window was key, so the row landed above or below the bar.
    private var centersOnPadTabBar: Bool {
        RootPageChrome.usesOverlayPushedBar && tabBarPlacement != .sidebar
    }

    private var topPadding: CGFloat {
        guard centersOnPadTabBar else {
            return RootPageChrome.pushedOverlayTopPadding(
                contentIgnoresTopSafeArea: contentIgnoresTopSafeArea,
                statusBarHeight: ScreenInsets.top
            )
        }
        return 0
    }

    private var lift: CGFloat {
        if centersOnPadTabBar { return 0 }
        return RootPageChrome.pushedOverlayLift(
            contentIgnoresTopSafeArea: contentIgnoresTopSafeArea,
            usesPadTopChrome: RootPageChrome.usesOverlayPushedBar,
            isSidebarVisible: tabBarPlacement == .sidebar
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ZelefinPadBackButton()
            Spacer(minLength: 0)
                .allowsHitTesting(false)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(isVisible ? 1 : 0)
        .offset(y: isVisible ? lift : lift - 18)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .modifier(PadTabBarRowAlignment(isActive: centersOnPadTabBar, layoutKey: layoutKey))
    }
}

#if targetEnvironment(macCatalyst)
enum MacChromeMetrics {
    /// Centers a row of controls on the window buttons, 26 pt down from the top of the window.
    static let topInset: CGFloat = 26 - ZelefinPillMetrics.height / 2
    /// The row and the gap under it, which page content starts below.
    static let rowHeight: CGFloat = topInset + ZelefinPillMetrics.height + 16
    /// Mac windows have no home-indicator inset, so the player scrubber needs its own lift.
    static let playerBottomInset: CGFloat = 28
    /// The traffic-light buttons occupy the top of the window. Player header controls start below them.
    static let playerTopInset: CGFloat = 40
}

struct MacPushedChromeRow<Trailing: View>: View {
    var isVisible: Bool = true
    @ViewBuilder var trailing: Trailing
    /// False at the root of a sidebar page, where there's nothing to go back to.
    @Environment(\.isPresented) private var isPushed

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if isPushed {
                ZelefinPadBackButton()
                    .macTitlebarControl()
            }
            Spacer(minLength: 0)
                .allowsHitTesting(false)
            trailing
                .macTitlebarControl()
        }
        .frame(height: ZelefinPillMetrics.height)
        .padding(.horizontal, 16)
        .padding(.top, MacChromeMetrics.topInset)
        .frame(maxWidth: .infinity, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
    }
}

/// Holds the pushed page's button row in a native view of its own. Drawn straight over the page's
/// scroll view, SwiftUI gave the clicks to the scroll view and the buttons never fired.
private struct MacHostedChrome<Row: View>: UIViewControllerRepresentable {
    var row: Row

    private func rooted(_ context: Context) -> AnyView {
        AnyView(row.environment(\.self, context.environment))
    }

    func makeUIViewController(context: Context) -> UIHostingController<AnyView> {
        let host = UIHostingController(rootView: rooted(context))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        return host
    }

    func updateUIViewController(_ host: UIHostingController<AnyView>, context: Context) {
        host.rootView = rooted(context)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: UIHostingController<AnyView>, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: MacChromeMetrics.topInset + ZelefinPillMetrics.height)
    }
}
#endif

/// Moves a row of 45pt glass controls onto the floating iPad tab bar's centre line: the tab bar
/// is measured on screen, and so is where the row would sit, so no safe-area constant is assumed.
/// Pushed pages, root headers and full-bleed pages all line up the same way.
private struct PadTabBarRowAlignment: ViewModifier {
    var isActive: Bool
    /// Changes whenever the page's layout does, so the tab bar is measured again.
    var layoutKey: CGSize = .zero
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    /// Nil until the marker reports, so the first frame does not jump.
    @State private var originY: CGFloat?
    @State private var tabBarMidY: CGFloat?

    private struct MeasureKey: Equatable {
        var isActive: Bool
        var layoutKey: CGSize
        var placement: String
    }

    private var offset: CGFloat {
        guard let originY else { return 0 }
        let statusBar = ScreenInsets.statusBar
        let midY = tabBarMidY ?? statusBar + RootPageChrome.padTabBarCenterBelowStatusBar
        // Never above the status bar, whatever a reading taken mid-transition said.
        let top = max(midY - ZelefinPillMetrics.height / 2, statusBar + 2)
        return top - originY
    }

    func body(content: Content) -> some View {
        content
            .offset(y: isActive ? offset : 0)
            // Measured off a marker the offset does not move. Reading the offset row itself fed each
            // new offset back into the next measurement and SwiftUI cycled until the app was killed.
            .background(alignment: .top) {
                Color.clear
                    .frame(height: 1)
                    .allowsHitTesting(false)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { origin in
                        // Recorded with the sidebar open too, so the row does not come back on a
                        // position left over from before the sidebar animation.
                        guard abs(origin - (originY ?? -1_000)) > 0.5 else { return }
                        originY = origin
                        measureTabBar()
                    }
            }
            .task(id: MeasureKey(isActive: isActive, layoutKey: layoutKey, placement: String(describing: tabBarPlacement))) {
                guard isActive else { return }
                // The floating bar slides in after a push, a tab switch or the sidebar closing. A
                // single early reading caught it mid-slide and parked the row above it, so follow it
                // until it holds still.
                var steady = 0
                for _ in 0..<20 where steady < 3 {
                    steady = measureTabBar() ? 0 : steady + 1
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
    }

    /// True when the reading moved the row.
    @discardableResult
    private func measureTabBar() -> Bool {
        guard isActive, let frame = PadTabBarLocator.frame() else { return false }
        guard abs(frame.midY - (tabBarMidY ?? -1)) > 0.5 else { return false }
        tabBarMidY = frame.midY
        return true
    }
}

/// Keeps a page's content below the floating iPad tab bar. iPadOS normally makes room for the bar in the
/// safe area, but can leave that out until something lays the window out again, and the page then starts
/// underneath the bar. This compares where the page starts with where the bar really is and adds what is missing.
private struct PadTabBarClearance: ViewModifier {
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: CGRect?
    @State private var tabBar: CGRect?
    @State private var windowWidth: CGFloat = 0

    private struct MeasureKey: Equatable {
        var page: CGRect?
        var placement: String
        var isActive: Bool
    }

    private var isSupported: Bool {
        #if targetEnvironment(macCatalyst) || os(tvOS)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .pad
        #endif
    }

    private var missing: CGFloat {
        // A sheet is narrower than the window, and the bar behind it is not over it.
        guard isSupported, tabBarPlacement != .sidebar, let page, let tabBar, page.width > windowWidth - 2 else { return 0 }
        return RootPageChrome.missingTabBarClearance(
            pageTop: page.minY,
            tabBarBottom: tabBar.maxY,
            statusBarHeight: ScreenInsets.statusBar
        )
    }

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, missing)
            // Outside the padding, so the room added here never feeds back into the measurement.
            .background {
                if isSupported {
                    Color.clear
                        .allowsHitTesting(false)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                            page = frame
                            measure()
                        }
                }
            }
            .task(id: MeasureKey(page: page, placement: String(describing: tabBarPlacement), isActive: scenePhase == .active)) {
                guard isSupported else { return }
                // The bar slides in after launch, a tab switch or the sidebar closing, so follow it for a moment.
                for _ in 0..<10 {
                    measure()
                    try? await Task.sleep(for: .milliseconds(150))
                    if Task.isCancelled { return }
                }
            }
    }

    private func measure() {
        guard let frame = PadTabBarLocator.frame() else { return }
        if let width = PadTabBarLocator.windowWidth, width != windowWidth { windowWidth = width }
        if abs(frame.maxY - (tabBar?.maxY ?? -1)) > 0.5 { tabBar = frame }
    }
}

extension View {
    /// For pages that start below the iPad tab bar. Pages that draw to the top of the screen don't need it.
    func zelefinClearsPadTabBar() -> some View { modifier(PadTabBarClearance()) }
}

/// The floating iPad tab bar's frame in window coordinates. Found by its public accessibility
/// trait, or by class name on releases that do not set it; nil when no top tab bar is showing.
enum PadTabBarLocator {
    @MainActor
    static var windowWidth: CGFloat? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let window = windowScene.windows.first(where: \.isKeyWindow) ?? windowScene.windows.first { return window.bounds.width }
        }
        return nil
    }

    @MainActor
    static func frame() -> CGRect? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            guard let window = windowScene.windows.first(where: \.isKeyWindow) ?? windowScene.windows.first else { continue }
            var candidates: [CGRect] = []
            collect(in: window, window: window, statusBar: ScreenInsets.statusBar, into: &candidates)
            // The floating bar is centred; a sidebar's leftover tab-bar views sit off to the side.
            return candidates.min { abs($0.midX - window.bounds.midX) < abs($1.midX - window.bounds.midX) }
        }
        return nil
    }

    @MainActor
    private static func collect(in view: UIView, window: UIWindow, statusBar: CGFloat, into candidates: inout [CGRect]) {
        for subview in view.subviews where !subview.isHidden && subview.alpha > 0.01 {
            let isTabBar = subview.accessibilityTraits.contains(.tabBar)
                || String(describing: type(of: subview)).contains("FloatingTabBar")
            if isTabBar {
                let frame = subview.convert(subview.bounds, to: window)
                // On screen, pill sized and below the status bar: a bar still sliding in from above,
                // or one parked off screen with the sidebar open, is not where the row should go.
                if frame.height > 20, frame.height < 120, frame.maxY < 200,
                   frame.minY >= statusBar - 2,
                   frame.minX >= 0, frame.maxX <= window.bounds.width,
                   frame.width < window.bounds.width * 0.95 {
                    candidates.append(frame)
                    continue
                }
            }
            collect(in: subview, window: window, statusBar: statusBar, into: &candidates)
        }
    }
}

private struct ZelefinPushedChromeModifier<Trailing: View>: ViewModifier {
    var title: String
    var contentIgnoresTopSafeArea: Bool
    var hidesToolbarBackground: Bool
    var chromeVisible: Bool
    var trailing: Trailing

    init(
        title: String,
        contentIgnoresTopSafeArea: Bool,
        hidesToolbarBackground: Bool,
        chromeVisible: Bool,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.contentIgnoresTopSafeArea = contentIgnoresTopSafeArea
        self.hidesToolbarBackground = hidesToolbarBackground
        self.chromeVisible = chromeVisible
        self.trailing = trailing()
    }

    func body(content: Content) -> some View {
        #if os(tvOS)
        // Hero pages clear the push chrome so Movies/Shows/Library detail matches Home.
        if contentIgnoresTopSafeArea {
            content.background(TVHeroEdgeBleed())
        } else {
            content.navigationTitle(title)
        }
        #elseif targetEnvironment(macCatalyst)
        macChrome(content)
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
        #else
        // Hero pages hide the system bar. Keep back and trailing pills on the
        // same overlay as iPad so iPhone does not shrink More in the toolbar.
        if RootPageChrome.usesOverlayPushedBar || hidesToolbarBackground {
            padChrome(content)
                .toolbar(.hidden, for: .navigationBar)
                .navigationBarBackButtonHidden(true)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .background(InteractivePopGestureEnabler())
        } else {
            iphoneChrome(content)
        }
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// macOS 27 gets the row as 1.0.2 drew it, straight over the page: there the hosted row is
    /// handed the click and its buttons never fire.
    @ViewBuilder
    private var macRow: some View {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            MacPushedChromeRow(isVisible: chromeVisible) { trailing }
        } else {
            MacHostedChrome(row: MacPushedChromeRow(isVisible: chromeVisible) { trailing })
        }
    }

    /// The Mac's row sits in the window's top strip, level with the close, minimize, and zoom
    /// buttons like the Search pill. Pages that keep the safe area start below the row.
    @ViewBuilder
    private func macChrome(_ content: Content) -> some View {
        if contentIgnoresTopSafeArea {
            ZStack(alignment: .top) {
                content
                macRow
            }
            .ignoresSafeArea(edges: .top)
        } else {
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    content
                        .safeAreaPadding(.top, max(0, MacChromeMetrics.rowHeight - geo.safeAreaInsets.top))
                    macRow
                        .ignoresSafeArea(edges: .top)
                }
            }
        }
    }
    #endif

    #if !os(tvOS)
    @ViewBuilder
    private func padChrome(_ content: Content) -> some View {
        if contentIgnoresTopSafeArea {
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    content
                    ZelefinPadPushedChrome(
                        contentIgnoresTopSafeArea: true,
                        isVisible: chromeVisible,
                        layoutKey: geo.size
                    ) {
                        trailing
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
        } else {
            content.zelefinClearsPadTabBar().overlay(alignment: .top) {
                ZelefinPadPushedChrome(contentIgnoresTopSafeArea: false, isVisible: chromeVisible) {
                    trailing
                }
            }
        }
    }

    @ViewBuilder
    private func iphoneChrome(_ content: Content) -> some View {
        if hidesToolbarBackground {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden(false)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    if Trailing.self != EmptyView.self {
                        ToolbarItem(placement: .topBarTrailing) {
                            trailing
                        }
                        .catalogToolbarHidesSystemBackground()
                    }
                }
        } else {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden(false)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(Color.zelefinPage, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    if Trailing.self != EmptyView.self {
                        ToolbarItem(placement: .topBarTrailing) {
                            trailing
                        }
                        .catalogToolbarHidesSystemBackground()
                    }
                }
        }
    }
    #endif
}

extension View {
    func zelefinPushedChrome<Trailing: View>(
        title: String = "",
        contentIgnoresTopSafeArea: Bool = false,
        hidesToolbarBackground: Bool = false,
        chromeVisible: Bool = true,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        modifier(
            ZelefinPushedChromeModifier(
                title: title,
                contentIgnoresTopSafeArea: contentIgnoresTopSafeArea,
                hidesToolbarBackground: hidesToolbarBackground,
                chromeVisible: chromeVisible,
                trailing: trailing
            )
        )
    }
}

/// A continuous slider on iPhone, iPad, and Mac. Apple TV has no slider, so the value steps with buttons.
struct ZelefinSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double?

    var body: some View {
        #if os(tvOS)
        HStack(spacing: 16) {
            Button {
                nudge(-resolvedStep)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 28)
            }
            Button {
                nudge(resolvedStep)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 28)
            }
        }
        .buttonStyle(.bordered)
        #else
        if let step {
            Slider(value: $value, in: range, step: step)
        } else {
            Slider(value: $value, in: range)
        }
        #endif
    }

    #if os(tvOS)
    private var resolvedStep: Double {
        if let step, step > 0 { return step }
        return max((range.upperBound - range.lowerBound) / 20, 0.01)
    }

    private func nudge(_ delta: Double) {
        let next = value + delta
        value = min(range.upperBound, max(range.lowerBound, next))
    }
    #endif
}

extension View {
    /// Inset grouped lists are an iPhone style. Apple TV uses a plain list.
    @ViewBuilder
    func zelefinInsetGroupedList() -> some View {
        #if os(tvOS)
        listStyle(.grouped)
        #else
        listStyle(.insetGrouped)
        #endif
    }

    @ViewBuilder
    func zelefinHiddenScrollBackground() -> some View {
        #if os(tvOS)
        self
        #else
        scrollContentBackground(.hidden)
        #endif
    }
}

#if os(tvOS)
/// iPhone and iPad navigation-bar modifiers. Apple TV has no status bar or navigation bar,
/// so the same calls compile and do nothing.
enum ZelefinNavigationTitleMode {
    case automatic
    case inline
    case large
}

enum ZelefinToolbarBars {
    case navigationBar
    case tabBar
    case bottomBar
}

enum ZelefinSearchPlacement {
    case navigationBarDrawer(displayMode: ZelefinSearchDisplayMode)
}

enum ZelefinSearchDisplayMode {
    case automatic
    case always
}

enum ZelefinTextSelection {
    case enabled
    case disabled
}

extension View {
    func navigationBarTitleDisplayMode(_ mode: ZelefinNavigationTitleMode) -> some View { self }

    func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> some View { self }

    func statusBarHidden(_ hidden: Bool = true) -> some View { self }

    func textSelection(_ selectability: ZelefinTextSelection) -> some View { self }

    func toolbar(_ visibility: Visibility, for bars: ZelefinToolbarBars...) -> some View { self }

    func toolbarBackground<S: ShapeStyle>(_ style: S, for bars: ZelefinToolbarBars...) -> some View { self }

    func toolbarBackground(_ visibility: Visibility, for bars: ZelefinToolbarBars...) -> some View { self }

    func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ZelefinToolbarBars...) -> some View { self }

    func toolbarColorScheme(_ colorScheme: ColorScheme, for bars: ZelefinToolbarBars...) -> some View { self }

    func searchable(
        text: Binding<String>,
        placement: ZelefinSearchPlacement,
        prompt: Text? = nil
    ) -> some View {
        searchable(text: text, prompt: prompt)
    }
}
#endif


/// A settings text field. On Apple TV it is the same rounded box the sign-in screen uses, spanning
/// the row edge to edge with a white outline when focused. Elsewhere it is a plain `TextField`.
struct ZelefinSettingsTextField: View {
    let title: String
    @Binding var text: String
    var secure = false
    var axis: Axis = .horizontal
    var keyboard: UIKeyboardType = .default
    var contentType: UITextContentType?
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.zelefinSurfaces) private var surfaces
    private static let tvHeight: CGFloat = 84
    #endif

    init(
        _ title: String,
        text: Binding<String>,
        secure: Bool = false,
        axis: Axis = .horizontal,
        keyboard: UIKeyboardType = .default,
        contentType: UITextContentType? = nil
    ) {
        self.title = title
        self._text = text
        self.secure = secure
        self.axis = axis
        self.keyboard = keyboard
        self.contentType = contentType
    }

    var body: some View {
        #if os(tvOS)
        let shown = text.isEmpty ? title : (secure ? String(repeating: "•", count: text.count) : text)
        let shape = PosterMetrics.shape
        ZStack(alignment: .leading) {
            TVLoginTextInput(
                text: $text,
                placeholder: title,
                isSecure: secure,
                keyboard: keyboard,
                contentType: contentType,
                submit: .done,
                height: Self.tvHeight,
                fontSize: 32,
                leadingInset: 28,
                onSubmit: {}
            )
            .frame(maxWidth: .infinity)
            .frame(height: Self.tvHeight)
            .focusEffectDisabled()
            .focused($isFocused)
            // The system draws its own pill over a text field. This opaque face sits above it, so
            // the box is always ours and the same width as the cards around it.
            shape
                .fill(surfaces.raised)
                .overlay { shape.fill(Color.white.opacity(isFocused ? 0.16 : 0)) }
                .allowsHitTesting(false)
            // The field keeps the text for the keyboard screen to preview. The face above hides it
            // here, so the value is drawn again on top of the face.
            Text(shown)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(text.isEmpty ? LoginPalette.primaryText.opacity(0.45) : LoginPalette.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
        }
        .frame(height: Self.tvHeight)
        .clipShape(shape)
        .overlay(shape.strokeBorder(isFocused ? Color.white : LoginPalette.divider, lineWidth: isFocused ? 3 : 1))
        .scaleEffect(isFocused ? 1.02 : 1)
        .animation(.easeOut(duration: 0.16), value: isFocused)
        .opacity(isEnabled ? 1 : 0.5)
        // The section's row card insets its content by 28 and 8. Pull the box out to the card's edge
        // so the field is exactly as wide as every other row.
        .padding(.horizontal, -28)
        .padding(.vertical, -8)
        #else
        if secure {
            SecureField(title, text: $text)
        } else if axis == .vertical {
            TextField(title, text: $text, axis: .vertical)
        } else {
            TextField(title, text: $text)
        }
        #endif
    }
}

#if os(tvOS)
/// The side dock's accent colors and edge line on a button. Every focused button fills the same way;
/// at rest a Play button has the selected-page tint and `washed` is the quieter one beside it.
struct TVAccentPill: ViewModifier {
    var washed = false
    /// Inside another pill: no fill or line of its own until it is focused.
    var bare = false
    @Environment(\.isFocused) private var isFocused
    @Environment(\.zelefinArtworkHex) private var artworkHex

    func body(content: Content) -> some View {
        content
            .foregroundStyle(ink)
            .background {
                // Dark underneath so the tint stays readable over bright artwork.
                Capsule()
                    .fill(Color.black.opacity(0.55))
                    .overlay { Capsule().fill(Color.accentColor.opacity(tint)) }
                    .opacity(bare && !isFocused ? 0 : 1)
            }
            // The same line the side dock has down its edge.
            .overlay { Capsule().strokeBorder(Color.accentColor.opacity(isFocused ? 0.8 : bare ? 0 : 0.28), lineWidth: 2) }
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .modifier(TVFollowArtwork(hex: artworkHex, focused: isFocused))
    }

    private var ink: Color {
        if isFocused { return .white }
        return washed ? Color.accentColor.opacity(0.7) : .accentColor
    }

    private var tint: Double {
        if isFocused { return 0.45 }
        return washed ? 0.08 : 0.18
    }
}

struct TVActionPill: ViewModifier {
    /// Height inside the opened More pill; with its padding that matches the Play button.
    static let height: CGFloat = 56

    func body(content: Content) -> some View {
        content
            .font(.system(size: 24, weight: .semibold))
            .frame(width: 64, height: Self.height)
            .modifier(TVAccentPill(washed: true, bare: true))
    }
}

extension EnvironmentValues {
    /// Set on the details page's action row, so menus inside it can match its buttons.
    @Entry var zelefinInActionRow = false
}

/// An icon in the pill the details page's More button opens into.
struct TVActionPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(TVActionPill())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct TVPlayProgressBar: View {
    let progress: Double
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let ink = isFocused ? Color.white : Color.accentColor
        CapsuleProgressBar(progress: progress, width: 72, height: 8, track: ink.opacity(0.28), fill: ink)
    }
}

/// Play on Home's featured banner and on the details page, so the two always read the same:
/// "Play", or a progress bar and time once the title has been started.
struct TVPlayLabel: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "play.fill")
                .font(.system(size: 22, weight: .bold))
            if isStarted {
                TVPlayProgressBar(progress: item.progress)
            }
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 44)
        .padding(.vertical, 16)
        .modifier(TVAccentPill())
    }

    private var isStarted: Bool { item.progress > 0.02 && item.progress < 0.95 }

    private var title: String {
        let play = AppLanguage.string("common.play", default: "Play")
        return isStarted ? item.playActionDurationLabel ?? play : play
    }
}

/// Play for a title with saved progress splits into Resume and Start Over when clicked.
struct TVResumePlayButton<PlayLabel: View>: View {
    let item: MediaItem
    var focused: FocusState<Bool>.Binding
    var onExpandedChange: (Bool) -> Void = { _ in }
    let play: (MediaItem) -> Void
    @ViewBuilder let label: PlayLabel

    private enum Choice { case resume, startOver }

    @State private var isExpanded = false
    @FocusState private var choice: Choice?

    var body: some View {
        Group {
            if isExpanded {
                HStack(spacing: 16) {
                    option(AppLanguage.string("player.resume", default: "Resume"), "play.fill", .resume) {
                        play(item)
                    }
                    option(AppLanguage.string("player.start_over", default: "Start Over"), "arrow.counterclockwise", .startOver) {
                        var fromStart = item
                        fromStart.playbackPosition = 0
                        play(fromStart)
                    }
                }
                .focusSection()
                .defaultFocus($choice, .resume)
                .onAppear { choice = .resume }
                // Back closes the choice first, and so does moving away from it.
                .onExitCommand { collapse(refocus: true) }
                .onChange(of: choice) { old, new in
                    if old != nil, new == nil { collapse(refocus: false) }
                }
            } else {
                Button {
                    if item.playbackPosition > 5 {
                        isExpanded = true
                        onExpandedChange(true)
                    } else {
                        play(item)
                    }
                } label: {
                    label
                }
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                .focused(focused)
                .accessibilityLabel(item.playbackPosition > 5
                    ? AppLanguage.string("player.resume", default: "Resume")
                    : AppLanguage.string("common.play", default: "Play"))
            }
        }
        .onChange(of: item.id) { _, _ in collapse(refocus: false) }
    }

    private func option(_ title: String, _ systemImage: String, _ value: Choice, action: @escaping () -> Void) -> some View {
        Button {
            collapse(refocus: false)
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 36)
                .padding(.vertical, 16)
                .modifier(TVAccentPill())
        }
        .buttonStyle(TVPlainButtonStyle())
        .focusEffectDisabled()
        .focused($choice, equals: value)
    }

    private func collapse(refocus: Bool) {
        guard isExpanded else { return }
        isExpanded = false
        onExpandedChange(false)
        guard refocus else { return }
        // The Play button has to be back on screen before it can take focus.
        Task { focused.wrappedValue = true }
    }
}
#endif

// MARK: - Loading skeletons

/// The pulsing grey shapes shown where artwork and text are still loading.
struct SkeletonBlock: View {
    var width: CGFloat?
    var height: CGFloat?
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white.opacity(0.13))
            .frame(width: width, height: height)
            .skeletonPulse()
            .accessibilityHidden(true)
    }
}

extension View {
    func skeletonPulse(_ active: Bool = true) -> some View { modifier(SkeletonPulse(active: active)) }
}

private struct SkeletonPulse: ViewModifier {
    var active = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion || !active {
            content
        } else {
            content.phaseAnimator([false, true]) { view, dim in
                view.opacity(dim ? 0.4 : 1)
            } animation: { _ in
                .easeInOut(duration: 0.85)
            }
        }
    }
}

private enum SkeletonMetrics {
    #if os(tvOS)
    static let inset: CGFloat = 79
    static let poster = CGSize(width: 250, height: 375)
    static let wide = CGSize(width: 420, height: 236)
    static let line: CGFloat = 24
    static let hero: CGFloat = 620
    static let spacing: CGFloat = 36
    #else
    static let inset: CGFloat = 16
    static let poster = CGSize(width: 120, height: 180)
    static let wide = CGSize(width: 232, height: 131)
    static let line: CGFloat = 13
    static let hero: CGFloat = 380
    static let spacing: CGFloat = 14
    #endif
}

/// Lines of text that haven't arrived, the last one short like the end of a paragraph.
struct SkeletonLines: View {
    var count = 3
    var width: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: SkeletonMetrics.line * 0.6) {
            ForEach(0..<count, id: \.self) { index in
                SkeletonBlock(height: SkeletonMetrics.line, cornerRadius: 5)
                    .padding(.trailing, index == count - 1 && count > 1 ? 96 : 0)
            }
        }
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
    }
}

private struct SkeletonCard: View {
    var size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SkeletonBlock(width: size.width, height: size.height, cornerRadius: PosterMetrics.cornerRadius)
            SkeletonBlock(width: size.width * 0.8, height: SkeletonMetrics.line, cornerRadius: 5)
            SkeletonBlock(width: size.width * 0.45, height: SkeletonMetrics.line * 0.85, cornerRadius: 5)
        }
    }
}

private struct SkeletonRow: View {
    var size: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SkeletonBlock(width: size.width * 1.4, height: SkeletonMetrics.line * 1.4, cornerRadius: 6)
            HStack(spacing: SkeletonMetrics.spacing) {
                ForEach(0..<12, id: \.self) { _ in SkeletonCard(size: size) }
            }
            // Runs off the trailing edge, like a real row, without widening the page.
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .padding(.leading, SkeletonMetrics.inset)
    }
}

/// A show's episode cards before the episodes arrive.
struct SkeletonEpisodes: View {
    var width: CGFloat?

    var body: some View {
        let width = width ?? SkeletonMetrics.wide.width
        SkeletonRow(size: CGSize(width: width, height: (width * 9 / 16).rounded()))
    }
}

/// A row of posters, such as related titles, before it arrives.
struct SkeletonPosterRow: View {
    var body: some View {
        SkeletonRow(size: SkeletonMetrics.poster)
    }
}

/// A YouTube channel's full-width video cards before they arrive.
struct SkeletonVideos: View {
    var count = 3

    var body: some View {
        VStack(spacing: 20) {
            ForEach(0..<count, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    SkeletonBlock(cornerRadius: 12)
                        .aspectRatio(16 / 9, contentMode: .fit)
                    HStack(alignment: .top, spacing: 12) {
                        SkeletonBlock(width: 36, height: 36, cornerRadius: 18)
                        SkeletonLines(count: 2)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

/// A list of rows, such as users or scheduled tasks, before it arrives.
struct SkeletonList: View {
    var rows = 6

    var body: some View {
        VStack(spacing: 18) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 14) {
                    SkeletonBlock(width: 44, height: 44, cornerRadius: 10)
                    SkeletonLines(count: 2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }
}

/// Home before the first rows arrive.
struct SkeletonHome: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                SkeletonBlock(height: SkeletonMetrics.hero, cornerRadius: 0)
                SkeletonRow(size: SkeletonMetrics.wide)
                SkeletonRow(size: SkeletonMetrics.poster)
            }
        }
        .scrollDisabled(true)
        .ignoresSafeArea(edges: .top)
    }
}

/// A grid of titles before it arrives. Sizes are fixed on purpose: measuring the scroll view it
/// sits in fed back into that view's layout and locked the page up on the Mac.
struct SkeletonGrid: View {
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: SkeletonMetrics.poster.width), spacing: SkeletonMetrics.spacing)],
            spacing: 20
        ) {
            ForEach(0..<18, id: \.self) { _ in SkeletonCard(size: SkeletonMetrics.poster) }
        }
        .padding(.horizontal, SkeletonMetrics.inset)
        .padding(.top, 12)
    }
}

/// A title's page before anything about it is known.
struct SkeletonDetail: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SkeletonBlock(height: SkeletonMetrics.hero, cornerRadius: 0)
                VStack(alignment: .leading, spacing: 14) {
                    SkeletonBlock(width: SkeletonMetrics.wide.width, height: SkeletonMetrics.line * 2)
                    SkeletonBlock(width: SkeletonMetrics.wide.width * 0.7, height: SkeletonMetrics.line, cornerRadius: 5)
                    SkeletonLines(count: 3, width: 860)
                }
                .padding(.horizontal, SkeletonMetrics.inset)
                SkeletonRow(size: SkeletonMetrics.poster)
            }
        }
        .scrollDisabled(true)
        .ignoresSafeArea(edges: .top)
    }
}

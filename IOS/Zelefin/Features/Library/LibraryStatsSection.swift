import SwiftUI

/// The Library page's own Stats section: this week's hours and counts, plus the top show and genre.
/// "Overview" opens the full Stats page. Nothing shows until there is some watch history.
struct LibraryStatsSection: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    private let loader = WatchStatsLoader.shared
    /// Evey keeps its own figures, shown in place of ones worked out from watch history.
    @State private var eveyStats: EveyMyStats?
    @State private var eveyFailed = false

    /// This week, or the last month when the week is still empty, so the section is rarely blank.
    private var summary: WatchStatsSummary {
        let week = WatchStatsEngine.summary(records: loader.records, totals: loader.totals, period: .week)
        if !week.isEmpty { return week }
        return WatchStatsEngine.summary(records: loader.records, totals: loader.totals, period: .month)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: sectionSpacing) {
            header
            if session.isEveyServer {
                eveyContent
            } else if loader.loadFailed, !loader.hasLoaded {
                placeholder
            } else if !loader.hasLoaded {
                // Same layout as the real section, with the numbers ticking until the history arrives.
                preview(WatchStatsSummary())
                    .environment(\.zelefinCountsLoading, true)
            } else if !loader.records.isEmpty {
                let s = summary
                #if os(tvOS)
                NavigationLink {
                    StatsView()
                } label: {
                    preview(s)
                }
                .buttonStyle(TVPlainButtonStyle())
                .focusEffectDisabled()
                #else
                preview(s)
                #endif
            } else {
                placeholder
            }
        }
        .task {
            if session.isEveyServer {
                await loadEvey()
            } else {
                await loader.load(session: session)
            }
        }
    }

    private func loadEvey() async {
        guard let library = session.library as? EveyLibraryClient else { return }
        eveyFailed = false
        do {
            eveyStats = try await library.myStats()
        } catch is CancellationError {
            return
        } catch {
            eveyFailed = eveyStats == nil
        }
    }

    @ViewBuilder
    private var eveyContent: some View {
        if let stats = eveyStats, !stats.isEmpty {
            #if os(tvOS)
            NavigationLink {
                StatsView()
            } label: {
                eveyPreview(stats)
            }
            .buttonStyle(TVPlainButtonStyle())
            .focusEffectDisabled()
            #else
            eveyPreview(stats)
            #endif
        } else if eveyFailed {
            Button {
                Task { await loadEvey() }
            } label: {
                eveyNote(AppLanguage.string("stats.load_failed", default: "Couldn’t load your stats. Tap to try again."))
            }
            .buttonStyle(.plain)
        } else {
            eveyNote(eveyStats == nil ? "Loading…" : AppLanguage.string("stats.empty_body", default: "Watch something and your stats will show up here."))
                #if os(tvOS)
                .focusable()
                #endif
        }
    }

    private func eveyNote(_ text: String) -> some View {
        Text(text)
            .font(smallFont)
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .padding(tilePadding)
            .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func eveyPreview(_ stats: EveyMyStats) -> some View {
        #if os(tvOS)
        let columns = 4
        #else
        let columns = 2
        #endif
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
            favouriteTile("Watch time", EveyMyStats.watched(stats.watchTime), "clock.fill")
            favouriteTile("Plays", stats.plays.formatted(), "play.fill")
            favouriteTile("Titles watched", stats.titles.formatted(), "film.fill")
            favouriteTile(AppLanguage.string("stats.top_genre", default: "Top genre"), stats.favouriteGenre, "theatermasks.fill")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(AppLanguage.string("stats.title", default: "Stats"))
                .font(titleFont)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            #if !os(tvOS)
            NavigationLink {
                StatsView()
            } label: {
                HStack(spacing: 4) {
                    Text(AppLanguage.string("stats.overview", default: "Overview"))
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AccentPreferences.current)
            }
            .buttonStyle(.plain)
            #endif
        }
    }

    /// Loading, or no watch history yet. The section stays so the Overview link is always there.
    private var placeholder: some View {
        Group {
            if loader.loadFailed {
                Button {
                    Task { await loader.load(session: session, force: true) }
                } label: {
                    Text(AppLanguage.string("stats.load_failed", default: "Couldn’t load your stats. Tap to try again."))
                        .font(smallFont)
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(.plain)
            } else if loader.hasLoaded {
                Text(AppLanguage.string("stats.empty_body", default: "Watch something and your stats will show up here."))
                    .font(smallFont)
                    .foregroundStyle(.white.opacity(0.6))
                    #if os(tvOS)
                    .focusable()
                    #endif
            }
        }
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .padding(tilePadding)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    #if os(tvOS)
    /// One wide row: the hours tile, the three counts and the top show, all readable from the sofa.
    private func preview(_ s: WatchStatsSummary) -> some View {
        HStack(spacing: TVStatsMetrics.gap) {
            TVHeroTile(summary: s, isFocusable: false)
                .frame(width: 700)
            TVCountTile(value: s.episodes, label: AppLanguage.string("stats.episodes", default: "Episodes"), symbol: "play.rectangle.fill", isFocusable: false)
            TVCountTile(value: s.shows, label: AppLanguage.string("stats.shows", default: "Shows"), symbol: "tv.fill", isFocusable: false)
            TVCountTile(value: s.movies, label: AppLanguage.string("stats.movies", default: "Movies"), symbol: "film.fill", isFocusable: false)
        }
    }
    #else
    private func preview(_ s: WatchStatsSummary) -> some View {
        VStack(spacing: 14) {
            StatsHeroSection(summary: s, isFocusable: false)
            if s.topShows.first != nil || s.topGenres.first != nil {
                HStack(spacing: 14) {
                    if let show = s.topShows.first {
                        favouriteTile(AppLanguage.string("stats.top_show", default: "Top show"), show.name, "tv.fill")
                    }
                    if let genre = s.topGenres.first {
                        favouriteTile(AppLanguage.string("stats.top_genre", default: "Top genre"), genre.name, "theatermasks.fill")
                    }
                }
            }
        }
    }
    #endif

    private func favouriteTile(_ label: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: iconSize - 4))
                .foregroundStyle(AccentPreferences.current)
                .frame(width: iconSize + 14, height: iconSize + 14)
                .background(AccentPreferences.current.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(smallFont)
                    .foregroundStyle(.white.opacity(0.6))
                Text(value)
                    .font(bodyFont.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(tilePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    #if os(tvOS)
    private var sectionSpacing: CGFloat { 20 }
    private var titleFont: Font { .system(size: 36, weight: .bold) }
    private var smallFont: Font { .system(size: 24, weight: .medium) }
    private var bodyFont: Font { .system(size: 30) }
    private var iconSize: CGFloat { 32 }
    private var tilePadding: CGFloat { 26 }
    private var radius: CGFloat { 36 }
    #else
    private var sectionSpacing: CGFloat { 12 }
    private var titleFont: Font { .title3.weight(.bold) }
    private var smallFont: Font { .caption.weight(.medium) }
    private var bodyFont: Font { .body }
    private var iconSize: CGFloat { 20 }
    private var tilePadding: CGFloat { 14 }
    private var radius: CGFloat { 26 }
    #endif
}

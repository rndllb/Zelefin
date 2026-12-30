import SwiftUI

/// The Library page's own Stats section: this week's hours and counts, plus the top show and genre.
/// A wide page (iPad, Mac) gets a dashboard with more figures instead of the phone's tiles stretched out.
/// "Overview" opens the full Stats page. Nothing shows until there is some watch history.
struct LibraryStatsSection: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    var pageWidth: CGFloat = 0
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
                preview(WatchStatsSummary(), isLoading: true)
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

    @ViewBuilder
    private func eveyPreview(_ stats: EveyMyStats) -> some View {
        #if os(tvOS)
        eveyTiles(stats, columns: 4)
        #else
        if isWide {
            VStack(spacing: 14) {
                eveyTiles(stats, columns: 4)
                cardRows(eveyCards(stats))
            }
        } else {
            eveyTiles(stats, columns: 2)
        }
        #endif
    }

    private func eveyTiles(_ stats: EveyMyStats, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns), spacing: 14) {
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
    private func preview(_ s: WatchStatsSummary, isLoading: Bool = false) -> some View {
        HStack(spacing: TVStatsMetrics.gap) {
            TVHeroTile(summary: s, isFocusable: false)
                .frame(width: 700)
            TVCountTile(value: s.episodes, label: AppLanguage.string("stats.episodes", default: "Episodes"), symbol: "play.rectangle.fill", isFocusable: false)
            TVCountTile(value: s.shows, label: AppLanguage.string("stats.shows", default: "Shows"), symbol: "tv.fill", isFocusable: false)
            TVCountTile(value: s.movies, label: AppLanguage.string("stats.movies", default: "Movies"), symbol: "film.fill", isFocusable: false)
        }
    }
    #else
    @ViewBuilder
    private func preview(_ s: WatchStatsSummary, isLoading: Bool = false) -> some View {
        if isWide {
            dashboard(s, isLoading: isLoading)
        } else {
            phonePreview(s)
        }
    }

    private func phonePreview(_ s: WatchStatsSummary) -> some View {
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

    // MARK: Wide layout

    private var isWide: Bool { pageWidth >= 700 }
    private var cardColumns: Int { pageWidth >= 1000 ? 3 : 2 }

    /// One small panel of the dashboard.
    private struct DashCard: Identifiable {
        enum Content {
            case rows([Row])
            case columns([WatchChartBar])
            case meters([WatchChartBar])
            case facts([WatchHighlight])
            case loading
        }
        struct Row: Identifiable {
            let id: String
            let name: String
            let detail: String
            /// Length of the bar under the row, 0 to 1.
            let fraction: Double
        }
        let id: String
        let title: String
        let content: Content
    }

    private func dashboard(_ s: WatchStatsSummary, isLoading: Bool) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                StatsHeroSection(summary: s, isFocusable: false, tileOnly: true)
                Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                    GridRow {
                        countTile(Double(s.episodes), AppLanguage.string("stats.episodes", default: "Episodes"), "play.rectangle.fill")
                        countTile(Double(s.shows), AppLanguage.string("stats.shows", default: "Shows"), "tv.fill")
                        countTile(Double(s.movies), AppLanguage.string("stats.movies", default: "Movies"), "film.fill")
                    }
                    GridRow {
                        countTile(
                            s.habits.averageSecondsPerActiveDay,
                            AppLanguage.string("stats.avg_per_day", default: "per active day"),
                            "clock.fill",
                            tickRange: 600...20_000,
                            format: { WatchFormat.duration($0) }
                        )
                        countTile(Double(s.habits.activeDays), AppLanguage.string("stats.active_days", default: "active days"), "calendar")
                        countTile(Double(s.habits.longestStreak), AppLanguage.string("stats.day_streak", default: "day streak"), "flame.fill")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            cardRows(isLoading ? loadingCards : cards(s))
        }
    }

    private var loadingCards: [DashCard] {
        [
            DashCard(id: "shows", title: AppLanguage.string("stats.top_shows", default: "Top Shows"), content: .loading),
            DashCard(id: "movies", title: AppLanguage.string("stats.top_movies", default: "Top Movies"), content: .loading),
            DashCard(id: "genres", title: AppLanguage.string("stats.top_genres", default: "Top Genres"), content: .loading),
            DashCard(id: "weekdays", title: AppLanguage.string("stats.by_weekday", default: "By day of the week"), content: .loading),
            DashCard(id: "time", title: AppLanguage.string("stats.by_time", default: "Time of day"), content: .loading),
            DashCard(id: "highlights", title: AppLanguage.string("stats.highlights", default: "Highlights"), content: .loading)
        ]
    }

    /// Cards with nothing to say are left out, and the rest close up.
    private func cards(_ s: WatchStatsSummary) -> [DashCard] {
        var cards: [DashCard] = []
        func ranked(_ id: String, _ title: String, _ rows: [WatchRanked]) {
            guard !rows.isEmpty else { return }
            let peak = max(rows.map(\.seconds).max() ?? 1, 1)
            cards.append(DashCard(id: id, title: title, content: .rows(rows.prefix(3).map {
                DashCard.Row(id: $0.id, name: $0.name, detail: WatchFormat.duration($0.seconds), fraction: $0.seconds / peak)
            })))
        }
        ranked("shows", AppLanguage.string("stats.top_shows", default: "Top Shows"), s.topShows)
        ranked("movies", AppLanguage.string("stats.top_movies", default: "Top Movies"), s.topMovies)
        ranked("genres", AppLanguage.string("stats.top_genres", default: "Top Genres"), s.topGenres)
        if s.habits.activeDays > 0 {
            cards.append(DashCard(id: "weekdays", title: AppLanguage.string("stats.by_weekday", default: "By day of the week"), content: .columns(s.habits.weekdays)))
            cards.append(DashCard(id: "time", title: AppLanguage.string("stats.by_time", default: "Time of day"), content: .meters(s.habits.dayParts)))
        }
        // The streak already has its own tile, and the two cards before this one show the favourite day and time.
        let facts = s.highlights.filter { !["streak", "weekday", "daypart"].contains($0.id) }
        if !facts.isEmpty {
            cards.append(DashCard(id: "highlights", title: AppLanguage.string("stats.highlights", default: "Highlights"), content: .facts(facts)))
        }
        return cards
    }

    private func eveyCards(_ stats: EveyMyStats) -> [DashCard] {
        var cards: [DashCard] = []
        if !stats.mostPlayed.isEmpty {
            let shown = stats.mostPlayed.prefix(3)
            let peak = max(shown.map(\.watchTime).max() ?? 1, 1)
            cards.append(DashCard(id: "played", title: "Most Played", content: .rows(shown.map {
                DashCard.Row(id: $0.id, name: $0.name, detail: EveyMyStats.watched($0.watchTime), fraction: $0.watchTime / peak)
            })))
        }
        if !stats.genres.isEmpty {
            cards.append(DashCard(id: "genres", title: "Genres", content: .rows(stats.genres.prefix(3).map {
                DashCard.Row(id: $0.id, name: $0.id, detail: "\($0.percent)%", fraction: Double($0.percent) / 100)
            })))
        }
        if stats.months.contains(where: { $0.hours > 0 }) {
            cards.append(DashCard(id: "months", title: "Monthly Activity", content: .columns(stats.months.enumerated().map {
                WatchChartBar(id: $0.offset, label: $0.element.id.formatted(.dateTime.month(.narrow)), seconds: $0.element.hours * 3600)
            })))
        }
        return cards
    }

    /// Rows of equally tall cards. A last row that isn't full shares the width, so no gap is left.
    private func cardRows(_ cards: [DashCard]) -> some View {
        let rows = stride(from: 0, to: cards.count, by: cardColumns).map { Array(cards[$0..<min($0 + cardColumns, cards.count)]) }
        return ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
            HStack(alignment: .top, spacing: 14) {
                ForEach(row) { dashCard($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dashCard(_ card: DashCard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(card.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            switch card.content {
            case .rows(let rows):
                ForEach(rows) { row in
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text(row.name).font(.subheadline).foregroundStyle(.white)
                            Spacer(minLength: 8)
                            Text(row.detail).font(smallFont.monospacedDigit()).foregroundStyle(.white.opacity(0.6)).layoutPriority(1)
                        }
                        .lineLimit(1)
                        meter(row.fraction)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .columns(let bars):
                columns(bars)
            case .meters(let bars):
                let total = max(bars.reduce(0) { $0 + $1.seconds }, 1)
                ForEach(bars) { bar in
                    HStack(spacing: 10) {
                        Text(bar.label).foregroundStyle(.white.opacity(0.8)).frame(width: 70, alignment: .leading)
                        meter(bar.seconds / total)
                        Text(WatchFormat.percent(bar.seconds / total)).monospacedDigit().foregroundStyle(.white.opacity(0.6)).frame(width: 40, alignment: .trailing)
                    }
                    .font(smallFont)
                    .lineLimit(1)
                    .frame(maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                }
            case .facts(let facts):
                ForEach(facts) { fact in
                    HStack(spacing: 10) {
                        Image(systemName: fact.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(AccentPreferences.current)
                            .frame(width: 30, height: 30)
                            .background(AccentPreferences.current.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fact.title).font(smallFont).foregroundStyle(.white.opacity(0.6))
                            Text(fact.detail).font(.subheadline).foregroundStyle(.white)
                        }
                        .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .loading:
                SkeletonLines(count: 5)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    private func meter(_ fraction: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.08))
                Capsule()
                    .fill(AccentPreferences.current)
                    .frame(width: fraction > 0 ? max(6, proxy.size.width * min(fraction, 1)) : 0)
            }
        }
        .frame(height: 6)
    }

    /// Pill columns that fill from the bottom, the tallest in solid accent. They take the card's spare height.
    private func columns(_ bars: [WatchChartBar]) -> some View {
        let peak = max(bars.map(\.seconds).max() ?? 1, 1)
        return HStack(spacing: 8) {
            ForEach(bars) { bar in
                let fraction = bar.seconds / peak
                VStack(spacing: 6) {
                    GeometryReader { proxy in
                        ZStack(alignment: .bottom) {
                            Capsule().fill(.white.opacity(0.07))
                            Capsule()
                                .fill(AccentPreferences.current.opacity(fraction == 1 ? 1 : 0.45))
                                .frame(height: bar.seconds > 0 ? max(14, proxy.size.height * fraction) : 0)
                        }
                    }
                    .frame(maxWidth: 26, minHeight: 90)
                    Text(bar.label)
                        .font(.system(size: 11, weight: fraction == 1 ? .bold : .regular))
                        .foregroundStyle(fraction == 1 ? AccentPreferences.current : .white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(bar.label), \(WatchFormat.duration(bar.seconds))")
            }
        }
    }

    private func countTile(
        _ value: Double,
        _ label: String,
        _ symbol: String,
        tickRange: ClosedRange<Double> = 1...99,
        format: @escaping (Double) -> String = { Int($0.rounded()).formatted() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(AccentPreferences.current)
                .frame(width: 30, height: 30)
                .background(AccentPreferences.current.opacity(0.16), in: Circle())
            AnimatedCount(target: value, tickRange: tickRange, format: format)
                .font(.system(size: 20, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(label.prefix(1).uppercased() + label.dropFirst())
                .font(smallFont)
                .foregroundStyle(.white.opacity(0.6))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(tilePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityElement(children: .combine)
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

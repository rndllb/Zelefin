import Charts
import CryptoKit
import SwiftUI

// MARK: - Loading

/// Fetches the user's watch history once and keeps it for the session, so reopening Stats is instant.
@MainActor
@Observable
final class WatchStatsLoader {
    static let shared = WatchStatsLoader()

    private(set) var records: [WatchRecord] = []
    private(set) var totals = WatchLibraryTotals()
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// The last attempt failed and there is nothing older to show.
    private(set) var loadFailed = false
    private var loadedKey: String?
    private var loadedAt = Date.distantPast

    /// Loads for the signed-in user. Switching users or servers starts over; the same user reuses the last
    /// load for ten minutes unless `force` is set.
    func load(session: SessionStore, force: Bool = false) async {
        guard let library = session.library, let saved = session.session else { return }
        let key = "\(saved.serverURL.absoluteString)|\(saved.userID)"
        if key != loadedKey {
            records = []
            totals = WatchLibraryTotals()
            hasLoaded = false
        } else if !force, hasLoaded, Date().timeIntervalSince(loadedAt) < 600 {
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        // Show the last saved stats straight away; the server's answer replaces them below.
        if !hasLoaded, let saved = await Self.readCache(key: key) {
            records = saved.records
            totals = saved.totals
            loadedKey = key
            loadedAt = .distantPast
            hasLoaded = true
        }

        async let counts = library.serverCatalogCounts()
        async let resume = library.resumeItemsIgnoringErrors()
        // With nothing to show yet, get the history without cast lists first: it answers much sooner.
        var quick: [WatchRecord]?
        if !hasLoaded {
            quick = await library.watchHistory(includePeople: false)
        }
        let (loadedCounts, loadedResume) = await (counts, resume)
        let loadedTotals = WatchLibraryTotals(
            movies: loadedCounts.movies,
            shows: loadedCounts.shows,
            episodes: loadedCounts.episodes,
            inProgress: loadedResume.count
        )
        if let quick, !Task.isCancelled {
            records = quick
            totals = loadedTotals
            loadedKey = key
            loadedAt = .distantPast
            loadFailed = false
            hasLoaded = true
        }

        // A failed or cancelled load is not "no history": keep what is already shown and try again next time.
        guard let loadedRecords = await library.watchHistory(includePeople: true), !Task.isCancelled else {
            loadFailed = !hasLoaded
            return
        }
        loadFailed = false
        loadedKey = key
        loadedAt = Date()
        records = loadedRecords
        totals = loadedTotals
        hasLoaded = true
        Self.writeCache(Cache(records: loadedRecords, totals: loadedTotals), key: key)
    }

    private struct Cache: Codable, Sendable {
        let records: [WatchRecord]
        let totals: WatchLibraryTotals
    }

    nonisolated private static func cacheURL(key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.cachesDirectory.appending(path: "watch-stats-\(name).json")
    }

    nonisolated private static func readCache(key: String) async -> Cache? {
        await Task.detached {
            (try? Data(contentsOf: cacheURL(key: key))).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
        }.value
    }

    nonisolated private static func writeCache(_ cache: Cache, key: String) {
        Task.detached(priority: .utility) {
            try? JSONEncoder().encode(cache).write(to: cacheURL(key: key), options: .atomic)
        }
    }
}

// MARK: - Page

struct StatsView: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(SessionStore.self) private var session
    @Environment(\.zelefinSurfaces) private var surfaces
    @State private var period: WatchPeriod = .week
    /// Evey's administrators can switch to the whole server's figures.
    @State private var scope: StatsScope = .mine
    @State private var isServerAdmin = false
    private let loader = WatchStatsLoader.shared

    private var summary: WatchStatsSummary {
        WatchStatsEngine.summary(records: loader.records, totals: loader.totals, period: period)
    }

    var body: some View {
        #if os(tvOS)
        TVStatsView()
        #else
        pageBody
        #endif
    }

    private var pageBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                if isServerAdmin {
                    Picker("", selection: $scope) {
                        ForEach(StatsScope.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                // Evey's own stats are all-time, so there's no period to pick.
                if scope == .mine, !session.isEveyServer {
                    periodPicker
                }
                if scope == .server {
                    EveyServerStatsView()
                } else if session.isEveyServer {
                    EveyMyStatsView()
                } else if !loader.hasLoaded, loader.loadFailed {
                    ContentUnavailableView {
                        Label(AppLanguage.string("stats.load_failed_title", default: "Couldn’t Load Stats"), systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(AppLanguage.string("stats.load_failed", default: "Couldn’t load your stats. Tap to try again."))
                    } actions: {
                        Button(AppLanguage.string("common.retry", default: "Try Again")) {
                            Task { await loader.load(session: session, force: true) }
                        }
                    }
                    .padding(.top, 40)
                } else if !loader.hasLoaded {
                    SkeletonList()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                } else if loader.records.isEmpty {
                    ContentUnavailableView(
                        AppLanguage.string("stats.empty_title", default: "No Watch History Yet"),
                        systemImage: "chart.bar.xaxis",
                        description: Text(AppLanguage.string("stats.empty_body", default: "Watch something and your stats will show up here."))
                    )
                    .padding(.top, 40)
                } else {
                    content(summary)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, topPadding)
            .padding(.bottom, 48)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .zelefinPageBackground()
        #if !os(tvOS)
        .navigationTitle(AppLanguage.string("stats.title", default: "Stats"))
        .navigationBarTitleDisplayMode(.large)
        .refreshable { await loader.load(session: session, force: true) }
        #endif
        .task { await loader.load(session: session) }
        .task { isServerAdmin = await (session.library as? EveyLibraryClient)?.isServerAdmin() == true }
    }

    // MARK: Layout constants

    private var sectionSpacing: CGFloat {
        #if os(tvOS)
        36
        #else
        20
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(tvOS)
        TVHomeLayout.margin
        #else
        16
        #endif
    }

    private var topPadding: CGFloat {
        #if os(tvOS)
        48
        #else
        8
        #endif
    }

    // MARK: Period

    private var periodPicker: some View {
        #if os(tvOS)
        HStack(spacing: 14) {
            ForEach(WatchPeriod.allCases) { option in
                TVChip(title: option.title, isOn: option == period) { period = option }
            }
        }
        .focusSection()
        #else
        Picker("", selection: $period) {
            ForEach(WatchPeriod.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        #endif
    }

    // MARK: Content

    private var accent: Color { AccentPreferences.current }

    @ViewBuilder
    private func content(_ s: WatchStatsSummary) -> some View {
        StatsHeroSection(summary: s)
        if s.isEmpty {
            StatsCard(title: AppLanguage.string("stats.nothing_title", default: "Nothing in this period")) {
                Text(AppLanguage.string("stats.nothing_body", default: "Try a longer period to see more."))
                    .font(bodyFont)
                    .foregroundStyle(.white.opacity(0.6))
            }
        } else {
            activity(s)
            habits(s.habits)
            rankedCard(AppLanguage.string("stats.top_shows", default: "Top Shows"), s.topShows, unit: "ep")
            rankedCard(AppLanguage.string("stats.top_movies", default: "Top Movies"), s.topMovies, unit: "plays")
            rankedCard(AppLanguage.string("stats.top_genres", default: "Top Genres"), s.topGenres, unit: "titles")
            rankedCard(AppLanguage.string("stats.top_actors", default: "Most Watched Actors"), s.topActors, unit: "titles")
            rankedCard(AppLanguage.string("stats.top_directors", default: "Most Watched Directors"), s.topDirectors, unit: "titles")
            taste(s.taste)
            if !s.highlights.isEmpty { highlights(s.highlights) }
        }
        if !s.onRepeat.isEmpty {
            rankedCard(AppLanguage.string("stats.on_repeat", default: "On Repeat"), s.onRepeat, unit: "plays", showsHours: false)
        }
        library(s.library)
        Text(AppLanguage.string(
            "stats.footnote",
            default: "A title counts in the period of its last play. Rewatches add up in All Time."
        ))
        .font(footnoteFont)
        .foregroundStyle(.white.opacity(0.45))
        #if os(tvOS)
        .focusable()
        #endif
    }

    private var footnoteFont: Font {
        #if os(tvOS)
        .system(size: 22)
        #else
        .caption
        #endif
    }

    // MARK: Activity

    private func activity(_ s: WatchStatsSummary) -> some View {
        StatsCard(title: AppLanguage.string("stats.activity", default: "Activity"), trailing: s.period.title) {
            smoothChart(s.chart, thinLabels: s.chart.count > 12)
        }
    }

    /// Smooth area curve with a dot per point and the peak picked out, in the style of a fitness trend line.
    private func smoothChart(_ bars: [WatchChartBar], thinLabels: Bool) -> some View {
        let peakID = bars.max(by: { $0.seconds < $1.seconds })?.id
        return Chart(bars) { bar in
            AreaMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [accent.opacity(0.38), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .foregroundStyle(accent)
            if bars.count <= 14 || bar.id == peakID {
                PointMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                    .symbolSize(bar.id == peakID ? 150 : 50)
                    .foregroundStyle(bar.id == peakID ? Color.white : accent)
            }
        }
        .chartXAxis {
            AxisMarks(values: bars.map(\.id)) { value in
                if let id = value.as(Int.self), let bar = bars.first(where: { $0.id == id }),
                   !thinLabels || id % max(1, bars.count / 6) == 0 {
                    AxisValueLabel {
                        Text(bar.label)
                            .font(.system(size: chartLabelSize, weight: id == peakID ? .bold : .regular))
                            .foregroundStyle(id == peakID ? accent : .white.opacity(0.55))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 4])).foregroundStyle(.white.opacity(0.1))
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text("\(hours.formatted(.number.precision(.fractionLength(0...1))))h")
                            .font(.system(size: chartLabelSize))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
            }
        }
        .frame(height: chartHeight)
    }

    private var chartHeight: CGFloat {
        #if os(tvOS)
        280
        #else
        180
        #endif
    }

    private var chartLabelSize: CGFloat {
        #if os(tvOS)
        20
        #else
        10
        #endif
    }

    // MARK: Habits

    private func habits(_ h: WatchHabits) -> some View {
        StatsCard(title: AppLanguage.string("stats.habits", default: "Habits")) {
            VStack(alignment: .leading, spacing: 20) {
                Text(AppLanguage.string("stats.by_weekday", default: "By day of the week"))
                    .font(smallFont)
                    .foregroundStyle(.white.opacity(0.6))
                pillColumns(h.weekdays)
                Text(AppLanguage.string("stats.by_time", default: "Time of day"))
                    .font(smallFont)
                    .foregroundStyle(.white.opacity(0.6))
                dayPartBars(h.dayParts)
                HStack(spacing: 12) {
                    factTile(WatchFormat.duration(h.averageSecondsPerActiveDay), AppLanguage.string("stats.avg_per_day", default: "per active day"))
                    factTile("\(h.activeDays)", AppLanguage.string("stats.active_days", default: "active days"))
                    factTile("\(h.longestStreak)", AppLanguage.string("stats.day_streak", default: "day streak"))
                }
            }
        }
    }

    /// Vertical pill gauges that fill from the bottom; the busiest one is solid accent.
    private func pillColumns(_ bars: [WatchChartBar]) -> some View {
        let peak = max(bars.map(\.seconds).max() ?? 1, 1)
        let height = pillHeight
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(bars) { bar in
                let fraction = bar.seconds / peak
                VStack(spacing: 8) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.white.opacity(0.07))
                        Capsule()
                            .fill(fraction == 1 ? accent : accent.opacity(0.45))
                            .frame(height: max(bar.seconds > 0 ? 18 : 0, height * fraction))
                    }
                    .frame(height: height)
                    Text(bar.label)
                        .font(.system(size: chartLabelSize + 1, weight: fraction == 1 ? .bold : .regular))
                        .foregroundStyle(fraction == 1 ? accent : .white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var pillHeight: CGFloat {
        #if os(tvOS)
        190
        #else
        120
        #endif
    }

    private func factTile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: tileNumberSize - 4, weight: .bold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
                .foregroundStyle(.white)
            Text(label)
                .font(smallFont)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(.white.opacity(0.06), in: PosterMetrics.shape)
    }

    private func dayPartBars(_ parts: [WatchChartBar]) -> some View {
        let total = max(parts.reduce(0) { $0 + $1.seconds }, 1)
        return VStack(spacing: 10) {
            ForEach(parts) { part in
                HStack(spacing: 12) {
                    Text(part.label)
                        .font(smallFont)
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: dayPartLabelWidth, alignment: .leading)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.08))
                            Capsule()
                                .fill(accent)
                                .frame(width: max(part.seconds > 0 ? 12 : 0, proxy.size.width * part.seconds / total))
                        }
                    }
                    .frame(height: 12)
                    Text(WatchFormat.percent(part.seconds / total))
                        .font(smallFont.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 56, alignment: .trailing)
                }
            }
        }
    }

    private var dayPartLabelWidth: CGFloat {
        #if os(tvOS)
        170
        #else
        86
        #endif
    }

    // MARK: Rankings

    private func rankedCard(_ title: String, _ rows: [WatchRanked], unit: String, showsHours: Bool = true) -> some View {
        Group {
            if !rows.isEmpty {
                StatsCard(title: title) {
                    let peak = max(rows.map(\.seconds).max() ?? 1, 1)
                    VStack(spacing: 16) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            rankedRow(index + 1, row, peak: peak, unit: unit, showsHours: showsHours)
                        }
                    }
                }
            }
        }
    }

    private func rankedRow(_ rank: Int, _ row: WatchRanked, peak: TimeInterval, unit: String, showsHours: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(smallFont.weight(.bold).monospacedDigit())
                    .foregroundStyle(rank == 1 ? .white : accent)
                    .frame(width: iconSize, height: iconSize)
                    .background(rank == 1 ? accent : accent.opacity(0.16), in: Circle())
                Text(row.name)
                    .font(bodyFont.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(detail(row, unit: unit, showsHours: showsHours))
                    .font(smallFont)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(accent.opacity(rank == 1 ? 1 : 0.6))
                        .frame(width: max(10, proxy.size.width * row.seconds / peak))
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ row: WatchRanked, unit: String, showsHours: Bool) -> String {
        let count = unit == "ep" ? "\(row.count) ep" : unit == "plays" ? "\(row.count)×" : "\(row.count) titles"
        return showsHours ? "\(WatchFormat.duration(row.seconds)) · \(count)" : count
    }

    // MARK: Taste

    private func taste(_ taste: WatchTaste) -> some View {
        Group {
            if taste.summary != nil || !taste.decades.isEmpty {
                StatsCard(title: AppLanguage.string("stats.taste_title", default: "Your Taste")) {
                    VStack(alignment: .leading, spacing: 18) {
                        if let summary = taste.summary {
                            Text(summary)
                                .font(bodyFont)
                                .foregroundStyle(.white)
                        }
                        if !taste.decades.isEmpty {
                            Text(AppLanguage.string("stats.decades", default: "Decades"))
                                .font(smallFont)
                                .foregroundStyle(.white.opacity(0.6))
                            decadeColumns(taste.decades)
                        }
                    }
                }
            }
        }
    }

    /// Thin capsule columns, oldest on the left, with the favourite decade in solid accent.
    private func decadeColumns(_ decades: [WatchRanked]) -> some View {
        let ordered = decades.reversed() as [WatchRanked]
        let peak = max(ordered.map(\.seconds).max() ?? 1, 1)
        let height = pillHeight * 0.8
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(ordered) { decade in
                let fraction = decade.seconds / peak
                VStack(spacing: 8) {
                    Capsule()
                        .fill(fraction == 1 ? accent : accent.opacity(0.4))
                        .frame(height: max(14, height * fraction))
                        .frame(maxHeight: height, alignment: .bottom)
                    Text(decade.name)
                        .font(.system(size: chartLabelSize + 1, weight: fraction == 1 ? .bold : .regular))
                        .foregroundStyle(fraction == 1 ? accent : .white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height + 30, alignment: .bottom)
            }
        }
    }

    // MARK: Highlights

    private func highlights(_ items: [WatchHighlight]) -> some View {
        StatsCard(title: AppLanguage.string("stats.highlights", default: "Highlights")) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: item.symbol)
                            .font(.system(size: iconSize - 4))
                            .foregroundStyle(accent)
                            .frame(width: iconSize + 14, height: iconSize + 14)
                            .background(accent.opacity(0.16), in: Circle())
                        Text(item.title)
                            .font(smallFont)
                            .foregroundStyle(.white.opacity(0.6))
                        Text(item.detail)
                            .font(bodyFont.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(.white.opacity(0.06), in: PosterMetrics.shape)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Library

    private func library(_ l: WatchLibraryProgress) -> some View {
        let watched = l.moviesWatched + l.episodesWatched
        let total = l.moviesTotal + l.episodesTotal
        let overall = total > 0 ? min(1, Double(watched) / Double(total)) : 0
        return VStack(spacing: 14) {
            StatsCard(title: AppLanguage.string("stats.overall", default: "Overall Progress")) {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        AnimatedCount(target: Double(watched), format: { "\(Int($0.rounded()).formatted()) / \(total.formatted())" })
                            .font(bodyFont.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                        Text(AppLanguage.string("stats.overall_caption", default: "movies and episodes watched"))
                            .font(smallFont)
                            .foregroundStyle(.white.opacity(0.6))
                        HStack(spacing: 8) {
                            Image(systemName: "play.circle.fill").foregroundStyle(accent)
                            AnimatedCount(target: Double(l.inProgress), format: { "\(Int($0.rounded())) " + AppLanguage.string("stats.in_progress_lower", default: "in progress") })
                                .font(smallFont)
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                    ProgressGauge(fraction: overall, tint: accent)
                        .frame(width: gaugeWidth, height: gaugeWidth / 2 + 6)
                }
            }
            StatsCard(title: AppLanguage.string("stats.library", default: "Library Progress")) {
                HStack(spacing: 24) {
                    ProgressRings(
                        values: [
                            ratio(l.moviesWatched, l.moviesTotal),
                            ratio(l.episodesWatched, l.episodesTotal),
                            ratio(l.showsStarted, l.showsTotal)
                        ],
                        tint: accent
                    )
                    .frame(width: ringSize, height: ringSize)
                    VStack(alignment: .leading, spacing: 14) {
                        ringLegend(1.0, AppLanguage.string("stats.movies", default: "Movies"), l.moviesWatched, l.moviesTotal)
                        ringLegend(0.65, AppLanguage.string("stats.episodes", default: "Episodes"), l.episodesWatched, l.episodesTotal)
                        ringLegend(0.4, AppLanguage.string("stats.shows_started", default: "Shows started"), l.showsStarted, l.showsTotal)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func ratio(_ part: Int, _ whole: Int) -> Double {
        whole > 0 ? min(1, Double(part) / Double(whole)) : 0
    }

    private func ringLegend(_ opacity: Double, _ title: String, _ watched: Int, _ total: Int) -> some View {
        HStack(spacing: 10) {
            Circle().fill(accent.opacity(opacity)).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(smallFont.weight(.semibold))
                    .foregroundStyle(.white)
                AnimatedCount(target: Double(watched), format: { value in
                    let now = Int(value.rounded())
                    return total > 0 ? "\(now.formatted()) of \(total.formatted()) · \(WatchFormat.percent(ratio(now, total)))" : "\(now.formatted())"
                })
                    .font(smallFont.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var gaugeWidth: CGFloat {
        #if os(tvOS)
        300
        #else
        170
        #endif
    }

    private var ringSize: CGFloat {
        #if os(tvOS)
        240
        #else
        130
        #endif
    }

    private var cardRadius: CGFloat {
        #if os(tvOS)
        36
        #else
        26
        #endif
    }

    private var padding: CGFloat {
        #if os(tvOS)
        32
        #else
        18
        #endif
    }

    // MARK: Type sizes

    private var bigNumberSize: CGFloat {
        #if os(tvOS)
        96
        #else
        54
        #endif
    }

    private var tileNumberSize: CGFloat {
        #if os(tvOS)
        44
        #else
        24
        #endif
    }

    private var bodyFont: Font {
        #if os(tvOS)
        .system(size: 30)
        #else
        .body
        #endif
    }

    private var labelFont: Font {
        #if os(tvOS)
        .system(size: 28, weight: .medium)
        #else
        .subheadline.weight(.medium)
        #endif
    }

    private var smallFont: Font {
        #if os(tvOS)
        .system(size: 24, weight: .medium)
        #else
        .caption.weight(.medium)
        #endif
    }

    private var iconSize: CGFloat {
        #if os(tvOS)
        32
        #else
        20
        #endif
    }
}

// MARK: - Count-up

/// A number that rolls up from zero to its total when it appears, and again whenever the total changes.
struct CountUpText: View, Animatable {
    var value: Double
    var format: (Double) -> String

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(format(value))
    }
}

private struct CountsLoadingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True while the numbers underneath are still being fetched, so counts tick instead of showing a spinner.
    var zelefinCountsLoading: Bool {
        get { self[CountsLoadingKey.self] }
        set { self[CountsLoadingKey.self] = newValue }
    }
}

/// Drives `CountUpText` from zero to `target`. While the total is not known yet (`isLoading`, or the environment's
/// loading flag) it ticks through random numbers instead, and rolls up to the real total once that arrives.
struct AnimatedCount: View {
    let target: Double
    var isLoading = false
    var duration: Double = 1.4
    /// What the ticking numbers range over while loading.
    var tickRange: ClosedRange<Double> = 100...99_999
    var format: (Double) -> String = { Int($0.rounded()).formatted() }
    @Environment(\.zelefinCountsLoading) private var environmentLoading
    @State private var shown: Double = 0

    var body: some View {
        if isLoading || environmentLoading {
            TimelineView(.periodic(from: .now, by: 0.07)) { _ in
                Text(format(Double.random(in: tickRange)))
            }
        } else {
            CountUpText(value: shown, format: format)
                .onAppear { animate() }
                .onChange(of: target) { animate() }
        }
    }

    private func animate() {
        withAnimation(.easeOut(duration: duration)) { shown = target }
    }
}

// MARK: - Hero

/// Solid accent tile with the headline number and a row of mini bars, plus three small count tiles.
/// Shared by the full Stats page and the Library page's Stats section.
struct StatsHeroSection: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(\.zelefinSurfaces) private var surfaces
    let summary: WatchStatsSummary
    /// The full page needs focus stops so the remote can scroll; a tappable preview supplies its own.
    var isFocusable = true
    /// Only the accent tile, as tall as its row and with wider bars, for the wide Library layout.
    var tileOnly = false

    private var accent: Color { AccentPreferences.current }

    var body: some View {
        let s = summary
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(s.period.sentenceTitle)
                        .font(labelFont)
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    if let change = s.changeVersusPrevious {
                        Label(WatchFormat.percent(abs(change)), systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(smallFont.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.2), in: Capsule())
                    }
                }
                if tileOnly { Spacer(minLength: 0) }
                HStack(alignment: .bottom, spacing: 18) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            AnimatedCount(target: s.seconds, tickRange: 3_600...3_600_000, format: { WatchFormat.hours($0) })
                                .font(.system(size: bigNumberSize, weight: .bold))
                                .monospacedDigit()
                            Text(AppLanguage.string("stats.hrs", default: "Hrs"))
                                .font(labelFont)
                                .foregroundStyle(.white.opacity(0.8))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(.white)
                        Text(AppLanguage.string("stats.hours", default: "hours watched"))
                            .font(smallFont)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    // The hours take the room they need and the bars get thinner, so the number stays on one line.
                    .layoutPriority(1)
                    miniBars(s.chart)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: tileOnly ? .infinity : nil, alignment: .leading)
            .background(
                LinearGradient(colors: [accent, accent.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
            )
            #if os(tvOS)
            .focusable(isFocusable)
            #endif
            if !tileOnly {
                HStack(spacing: 14) {
                    statTile(s.episodes, AppLanguage.string("stats.episodes", default: "Episodes"), "play.rectangle.fill")
                    statTile(s.shows, AppLanguage.string("stats.shows", default: "Shows"), "tv.fill")
                    statTile(s.movies, AppLanguage.string("stats.movies", default: "Movies"), "film.fill")
                }
            }
        }
    }

    /// White capsule bars on the accent tile, like a row of level meters.
    private func miniBars(_ bars: [WatchChartBar]) -> some View {
        let shown = Array(bars.suffix(bars.count > 14 ? 14 : bars.count))
        let peak = max(shown.map(\.seconds).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(shown) { bar in
                Capsule()
                    .fill(.white.opacity(bar.seconds > 0 ? 0.95 : 0.3))
                    .frame(height: max(8, miniBarHeight * bar.seconds / peak))
                    .frame(minWidth: 3, maxWidth: miniBarWidth)
            }
        }
        .frame(height: miniBarHeight, alignment: .bottom)
    }

    private func statTile(_ value: Int, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: iconSize - 4))
                .foregroundStyle(accent)
                .frame(width: iconSize + 14, height: iconSize + 14)
                .background(accent.opacity(0.16), in: Circle())
            AnimatedCount(target: Double(value))
                .font(.system(size: tileNumberSize, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(label)
                .font(smallFont)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding * 0.8)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        #if os(tvOS)
        .focusable(isFocusable)
        #endif
    }

    #if os(tvOS)
    private var miniBarWidth: CGFloat { 14 }
    private var miniBarHeight: CGFloat { 110 }
    private var cardRadius: CGFloat { 36 }
    private var padding: CGFloat { 32 }
    private var bigNumberSize: CGFloat { 96 }
    private var tileNumberSize: CGFloat { 44 }
    private var iconSize: CGFloat { 32 }
    private var labelFont: Font { .system(size: 28, weight: .medium) }
    private var smallFont: Font { .system(size: 24, weight: .medium) }
    #else
    private var miniBarWidth: CGFloat { tileOnly ? 14 : 8 }
    private var miniBarHeight: CGFloat { tileOnly ? 110 : 64 }
    private var cardRadius: CGFloat { 26 }
    private var padding: CGFloat { 18 }
    private var bigNumberSize: CGFloat { 54 }
    private var tileNumberSize: CGFloat { 24 }
    private var iconSize: CGFloat { 20 }
    private var labelFont: Font { .subheadline.weight(.medium) }
    private var smallFont: Font { .caption.weight(.medium) }
    #endif
}

// MARK: - Card

/// A titled, softly rounded panel for one Stats section.
struct StatsCard<Content: View>: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(\.zelefinSurfaces) private var surfaces
    let title: String
    var trailing: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title)
                    .font(titleFont)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(trailingFont)
                        .foregroundStyle(AccentPreferences.current)
                }
            }
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        #if os(tvOS)
        // A scroll view with nothing focusable can't be scrolled with the remote.
        .focusable()
        #endif
    }

    private var titleFont: Font {
        #if os(tvOS)
        .system(size: 32, weight: .bold)
        #else
        .headline
        #endif
    }

    private var trailingFont: Font {
        #if os(tvOS)
        .system(size: 26, weight: .semibold)
        #else
        .subheadline.weight(.semibold)
        #endif
    }

    private var padding: CGFloat {
        #if os(tvOS)
        32
        #else
        18
        #endif
    }

    private var radius: CGFloat {
        #if os(tvOS)
        36
        #else
        26
        #endif
    }
}

// MARK: - Gauge and rings

/// A semicircle meter with a round-capped fill and the percentage in the middle.
struct ProgressGauge: View {
    let fraction: Double
    let tint: Color
    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let line = width * 0.14
            ZStack {
                GaugeArc().stroke(tint.opacity(0.18), style: StrokeStyle(lineWidth: line, lineCap: .round))
                GaugeArc(progress: shown).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                CountUpText(value: shown, format: { WatchFormat.percent($0) })
                    .font(.system(size: width * 0.2, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .offset(y: width * 0.1)
            }
            .padding(line / 2)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.4)) { shown = fraction } }
        .onChange(of: fraction) { withAnimation(.easeOut(duration: 1.4)) { shown = fraction } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WatchFormat.percent(fraction))
    }
}

private struct GaugeArc: Shape {
    var progress: Double = 1

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width / 2, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.maxY)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(180),
            endAngle: .degrees(180 + 180 * max(0.001, min(1, progress))),
            clockwise: false
        )
        return path
    }
}

/// Concentric rings, outermost first, each filled clockwise from the top.
struct ProgressRings: View {
    let values: [Double]
    let tint: Color
    /// 0 to 1, so every ring fills up to its value together.
    @State private var reveal: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let line = size * 0.1
            ZStack {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    let inset = CGFloat(index) * (line + size * 0.03)
                    let opacity = [1.0, 0.65, 0.4][min(index, 2)]
                    Circle()
                        .stroke(tint.opacity(0.14), lineWidth: line)
                        .padding(inset + line / 2)
                    Circle()
                        .trim(from: 0, to: max(0.005, value * reveal))
                        .stroke(tint.opacity(opacity), style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset + line / 2)
                }
            }
            .frame(width: size, height: size)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.4)) { reveal = 1 } }
        .accessibilityHidden(true)
    }
}

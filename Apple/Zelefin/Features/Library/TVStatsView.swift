#if os(tvOS)
import Charts
import SwiftUI

// MARK: - Page

/// Stats laid out for the living room: one wide landscape page of side-by-side panels, big type, and only a
/// few rows per list, instead of the phone's single stacked column.
struct TVStatsView: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(SessionStore.self) private var session
    @State private var period: WatchPeriod = .week
    @State private var scope: StatsScope = .mine
    @State private var isServerAdmin = false
    private let loader = WatchStatsLoader.shared

    private var summary: WatchStatsSummary {
        WatchStatsEngine.summary(records: loader.records, totals: loader.totals, period: period)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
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
                    .padding(.top, 60)
                } else if !loader.hasLoaded {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 120)
                } else if loader.records.isEmpty {
                    ContentUnavailableView(
                        AppLanguage.string("stats.empty_title", default: "No Watch History Yet"),
                        systemImage: "chart.bar.xaxis",
                        description: Text(AppLanguage.string("stats.empty_body", default: "Watch something and your stats will show up here."))
                    )
                    .padding(.top, 60)
                } else {
                    content(summary)
                }
            }
            .padding(.horizontal, TVHomeLayout.margin)
            .padding(.top, 48)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .zelefinPageBackground()
        .task { await loader.load(session: session) }
        .task { isServerAdmin = await (session.library as? EveyLibraryClient)?.isServerAdmin() == true }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 32) {
            Text(AppLanguage.string("stats.title", default: "Stats"))
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(.white)
            Spacer(minLength: 24)
            HStack(spacing: 14) {
                if isServerAdmin {
                    ForEach(StatsScope.allCases) { option in
                        TVChip(title: option.title, isOn: option == scope) { scope = option }
                    }
                    .padding(.trailing, scope == .mine ? 8 : 0)
                }
                if scope == .mine, !session.isEveyServer {
                    ForEach(WatchPeriod.allCases) { option in
                        TVChip(title: option.title, isOn: option == period) { period = option }
                    }
                }
            }
            .focusSection()
        }
    }

    @ViewBuilder
    private func content(_ s: WatchStatsSummary) -> some View {
        // Row 1: the headline tile with its counts, next to the activity curve.
        HStack(alignment: .top, spacing: TVStatsMetrics.gap) {
            VStack(spacing: TVStatsMetrics.gap) {
                TVHeroTile(summary: s)
                HStack(spacing: TVStatsMetrics.gap) {
                    TVCountTile(value: s.episodes, label: AppLanguage.string("stats.episodes", default: "Episodes"), symbol: "play.rectangle.fill")
                    TVCountTile(value: s.shows, label: AppLanguage.string("stats.shows", default: "Shows"), symbol: "tv.fill")
                    TVCountTile(value: s.movies, label: AppLanguage.string("stats.movies", default: "Movies"), symbol: "film.fill")
                }
            }
            .frame(width: 700)
            if s.isEmpty {
                StatsCard(title: AppLanguage.string("stats.nothing_title", default: "Nothing in this period")) {
                    Text(AppLanguage.string("stats.nothing_body", default: "Try a longer period to see more."))
                        .font(.system(size: 30))
                        .foregroundStyle(.white.opacity(0.6))
                }
            } else {
                StatsCard(title: AppLanguage.string("stats.activity", default: "Activity"), trailing: s.period.title) {
                    TVActivityChart(bars: s.chart)
                }
            }
        }
        if !s.isEmpty {
            HStack(alignment: .top, spacing: TVStatsMetrics.gap) {
                habits(s.habits)
                ranked(AppLanguage.string("stats.top_shows", default: "Top Shows"), s.topShows, unit: "ep")
                ranked(AppLanguage.string("stats.top_movies", default: "Top Movies"), s.topMovies, unit: "plays")
            }
            HStack(alignment: .top, spacing: TVStatsMetrics.gap) {
                ranked(AppLanguage.string("stats.top_genres", default: "Top Genres"), s.topGenres, unit: "titles")
                ranked(AppLanguage.string("stats.top_actors", default: "Most Watched Actors"), s.topActors, unit: "titles")
                ranked(AppLanguage.string("stats.top_directors", default: "Most Watched Directors"), s.topDirectors, unit: "titles")
            }
            HStack(alignment: .top, spacing: TVStatsMetrics.gap) {
                taste(s.taste)
                if !s.highlights.isEmpty { highlights(s.highlights) }
                if !s.onRepeat.isEmpty {
                    ranked(AppLanguage.string("stats.on_repeat", default: "On Repeat"), s.onRepeat, unit: "plays", showsHours: false)
                }
            }
        }
        library(s.library)
        Text(AppLanguage.string("stats.footnote", default: "A title counts in the period of its last play. Rewatches add up in All Time."))
            .font(.system(size: 22))
            .foregroundStyle(.white.opacity(0.45))
            .focusable()
    }

    private var accent: Color { AccentPreferences.current }

    // MARK: Habits

    private func habits(_ h: WatchHabits) -> some View {
        StatsCard(title: AppLanguage.string("stats.habits", default: "Habits")) {
            VStack(alignment: .leading, spacing: 22) {
                weekdayPills(h.weekdays)
                HStack(spacing: 12) {
                    fact(WatchFormat.duration(h.averageSecondsPerActiveDay), AppLanguage.string("stats.avg_per_day", default: "per active day"))
                    fact("\(h.activeDays)", AppLanguage.string("stats.active_days", default: "active days"))
                    fact("\(h.longestStreak)", AppLanguage.string("stats.day_streak", default: "day streak"))
                }
            }
        }
    }

    private func weekdayPills(_ bars: [WatchChartBar]) -> some View {
        let peak = max(bars.map(\.seconds).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(bars) { bar in
                let fraction = bar.seconds / peak
                VStack(spacing: 10) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.white.opacity(0.07))
                        Capsule()
                            .fill(fraction == 1 ? accent : accent.opacity(0.45))
                            .frame(height: max(bar.seconds > 0 ? 22 : 0, 200 * fraction))
                    }
                    .frame(height: 200)
                    Text(bar.label)
                        .font(.system(size: 22, weight: fraction == 1 ? .bold : .regular))
                        .foregroundStyle(fraction == 1 ? accent : .white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func fact(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 34, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
            Text(label)
                .font(.system(size: 20))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .background(.white.opacity(0.06), in: PosterMetrics.shape)
    }

    // MARK: Rankings

    @ViewBuilder
    private func ranked(_ title: String, _ rows: [WatchRanked], unit: String, showsHours: Bool = true) -> some View {
        StatsCard(title: title) {
            if rows.isEmpty {
                Text("—").font(.system(size: 30)).foregroundStyle(.white.opacity(0.4))
            } else {
                let shown = Array(rows.prefix(5))
                let peak = max(shown.map(\.seconds).max() ?? 1, 1)
                VStack(spacing: 18) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                        rankedRow(index + 1, row, peak: peak, unit: unit, showsHours: showsHours)
                    }
                }
            }
        }
        // Every panel in a row is as tall as the tallest, so the grid reads as a clean block.
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func rankedRow(_ rank: Int, _ row: WatchRanked, peak: TimeInterval, unit: String, showsHours: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("\(rank)")
                    .font(.system(size: 24, weight: .bold).monospacedDigit())
                    .foregroundStyle(rank == 1 ? .white : accent)
                    .frame(width: 44, height: 44)
                    .background(rank == 1 ? accent : accent.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(detail(row, unit: unit, showsHours: showsHours))
                        .font(.system(size: 21))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(accent.opacity(rank == 1 ? 1 : 0.6))
                        .frame(width: max(10, proxy.size.width * row.seconds / peak))
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ row: WatchRanked, unit: String, showsHours: Bool) -> String {
        let count = unit == "ep" ? "\(row.count) ep" : unit == "plays" ? "\(row.count)×" : "\(row.count) titles"
        return showsHours ? "\(WatchFormat.duration(row.seconds)) · \(count)" : count
    }

    // MARK: Taste and highlights

    private func taste(_ taste: WatchTaste) -> some View {
        StatsCard(title: AppLanguage.string("stats.taste_title", default: "Your Taste")) {
            VStack(alignment: .leading, spacing: 20) {
                if let summary = taste.summary {
                    Text(summary)
                        .font(.system(size: 28))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                }
                decadeColumns(taste.decades)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func decadeColumns(_ decades: [WatchRanked]) -> some View {
        let ordered = Array((decades.reversed() as [WatchRanked]).suffix(7))
        let peak = max(ordered.map(\.seconds).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(ordered) { decade in
                let fraction = decade.seconds / peak
                VStack(spacing: 10) {
                    Capsule()
                        .fill(fraction == 1 ? accent : accent.opacity(0.4))
                        .frame(height: max(18, 150 * fraction))
                        .frame(maxHeight: 150, alignment: .bottom)
                    Text(decade.name)
                        .font(.system(size: 21, weight: fraction == 1 ? .bold : .regular))
                        .foregroundStyle(fraction == 1 ? accent : .white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 190, alignment: .bottom)
            }
        }
    }

    private func highlights(_ items: [WatchHighlight]) -> some View {
        StatsCard(title: AppLanguage.string("stats.highlights", default: "Highlights")) {
            VStack(spacing: 14) {
                ForEach(items.prefix(4)) { item in
                    HStack(spacing: 16) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 26))
                            .foregroundStyle(accent)
                            .frame(width: 58, height: 58)
                            .background(accent.opacity(0.16), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 21))
                                .foregroundStyle(.white.opacity(0.6))
                            Text(item.detail)
                                .font(.system(size: 27, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Library progress

    private func library(_ l: WatchLibraryProgress) -> some View {
        let watched = l.moviesWatched + l.episodesWatched
        let total = l.moviesTotal + l.episodesTotal
        let overall = total > 0 ? min(1, Double(watched) / Double(total)) : 0
        return HStack(alignment: .top, spacing: TVStatsMetrics.gap) {
            StatsCard(title: AppLanguage.string("stats.overall", default: "Overall Progress")) {
                HStack(spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        AnimatedCount(target: Double(watched), format: { "\(Int($0.rounded()).formatted()) / \(total.formatted())" })
                            .font(.system(size: 34, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                        Text(AppLanguage.string("stats.overall_caption", default: "movies and episodes watched"))
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.6))
                        HStack(spacing: 10) {
                            Image(systemName: "play.circle.fill").foregroundStyle(accent)
                            AnimatedCount(target: Double(l.inProgress), format: { "\(Int($0.rounded())) " + AppLanguage.string("stats.in_progress_lower", default: "in progress") })
                                .font(.system(size: 24))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .padding(.top, 8)
                    }
                    Spacer(minLength: 0)
                    ProgressGauge(fraction: overall, tint: accent)
                        .frame(width: 320, height: 166)
                }
            }
            StatsCard(title: AppLanguage.string("stats.library", default: "Library Progress")) {
                HStack(spacing: 32) {
                    ProgressRings(
                        values: [ratio(l.moviesWatched, l.moviesTotal), ratio(l.episodesWatched, l.episodesTotal), ratio(l.showsStarted, l.showsTotal)],
                        tint: accent
                    )
                    .frame(width: 210, height: 210)
                    VStack(alignment: .leading, spacing: 14) {
                        legend(1.0, AppLanguage.string("stats.movies", default: "Movies"), l.moviesWatched, l.moviesTotal)
                        legend(0.65, AppLanguage.string("stats.episodes", default: "Episodes"), l.episodesWatched, l.episodesTotal)
                        legend(0.4, AppLanguage.string("stats.shows_started", default: "Shows started"), l.showsStarted, l.showsTotal)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func ratio(_ part: Int, _ whole: Int) -> Double {
        whole > 0 ? min(1, Double(part) / Double(whole)) : 0
    }

    private func legend(_ opacity: Double, _ title: String, _ watched: Int, _ total: Int) -> some View {
        HStack(spacing: 12) {
            Circle().fill(accent.opacity(opacity)).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                AnimatedCount(target: Double(watched), format: { value in
                    let now = Int(value.rounded())
                    return total > 0 ? "\(now.formatted()) of \(total.formatted()) · \(WatchFormat.percent(ratio(now, total)))" : "\(now.formatted())"
                })
                    .font(.system(size: 21).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared TV pieces

enum TVStatsMetrics {
    static let gap: CGFloat = 28
    static let radius: CGFloat = 36
}

/// Solid accent tile: the period, the hours in very large type, and a row of level bars.
struct TVHeroTile: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    let summary: WatchStatsSummary
    var isFocusable = true
    private var accent: Color { AccentPreferences.current }

    var body: some View {
        let s = summary
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(s.period.sentenceTitle)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if let change = s.changeVersusPrevious {
                    Label(WatchFormat.percent(abs(change)), systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.2), in: Capsule())
                }
            }
            HStack(alignment: .bottom, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        AnimatedCount(target: s.seconds, tickRange: 3_600...3_600_000, format: { WatchFormat.hours($0) })
                            .font(.system(size: 112, weight: .bold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        Text(AppLanguage.string("stats.hrs", default: "Hrs"))
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .foregroundStyle(.white)
                    Text(AppLanguage.string("stats.hours", default: "hours watched"))
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer(minLength: 0)
                miniBars(s.chart)
            }
        }
        .padding(34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [accent, accent.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: TVStatsMetrics.radius, style: .continuous)
        )
        .focusable(isFocusable)
    }

    private func miniBars(_ bars: [WatchChartBar]) -> some View {
        let shown = Array(bars.suffix(min(bars.count, 12)))
        let peak = max(shown.map(\.seconds).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(shown) { bar in
                Capsule()
                    .fill(.white.opacity(bar.seconds > 0 ? 0.95 : 0.3))
                    .frame(width: 12, height: max(10, 110 * bar.seconds / peak))
            }
        }
        .frame(height: 110, alignment: .bottom)
    }
}

/// A big number with a label and icon, sized to be read from the sofa.
struct TVCountTile: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    @Environment(\.zelefinSurfaces) private var surfaces
    let value: Int
    let label: String
    let symbol: String
    var isFocusable = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(AccentPreferences.current)
                .frame(width: 56, height: 56)
                .background(AccentPreferences.current.opacity(0.16), in: Circle())
            AnimatedCount(target: Double(value))
                .font(.system(size: 54, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(.white)
            Text(label)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(26)
        .background(surfaces.raised, in: RoundedRectangle(cornerRadius: TVStatsMetrics.radius, style: .continuous))
        .focusable(isFocusable)
    }
}

/// Smooth area curve with a dot per point and the peak picked out, tall enough to read from across the room.
private struct TVActivityChart: View {
    // Reading these makes the view redraw when the accent changes; `AccentPreferences.current` alone does not.
    @AppStorage(AccentPreferences.presetIdKey) private var accentPresetWatch = AccentPreferences.defaultId
    @AppStorage(AccentPreferences.customHexKey) private var accentHexWatch = AccentPreferences.defaultCustomHex
    let bars: [WatchChartBar]
    private var accent: Color { AccentPreferences.current }

    var body: some View {
        let peakID = bars.max(by: { $0.seconds < $1.seconds })?.id
        let thin = bars.count > 12
        Chart(bars) { bar in
            AreaMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [accent.opacity(0.38), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 5, lineCap: .round))
                .foregroundStyle(accent)
            if bars.count <= 14 || bar.id == peakID {
                PointMark(x: .value("Period", bar.id), y: .value("Hours", bar.seconds / 3600))
                    .symbolSize(bar.id == peakID ? 360 : 120)
                    .foregroundStyle(bar.id == peakID ? Color.white : accent)
            }
        }
        .chartXAxis {
            AxisMarks(values: bars.map(\.id)) { value in
                if let id = value.as(Int.self), let bar = bars.first(where: { $0.id == id }),
                   !thin || id % max(1, bars.count / 6) == 0 {
                    AxisValueLabel {
                        Text(bar.label)
                            .font(.system(size: 22, weight: id == peakID ? .bold : .regular))
                            .foregroundStyle(id == peakID ? accent : .white.opacity(0.6))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [4, 6])).foregroundStyle(.white.opacity(0.12))
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text("\(hours.formatted(.number.precision(.fractionLength(0...1))))h")
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
        }
        .frame(height: 400)
    }
}
#endif

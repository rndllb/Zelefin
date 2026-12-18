import Foundation
import JellyfinAPI

// MARK: - Records

/// One person credited on a watched title (the top-billed cast and the directors).
struct WatchPerson: Hashable, Sendable, Codable {
    let id: String
    let name: String
    let isDirector: Bool
    let imageTag: String?
}

/// One watched movie or episode, boiled down to what the stats need.
///
/// Jellyfin and Emby keep a title's *last* play date and its play count, not every play. So a title
/// counts in the period its last play falls in, and rewatches only add up in "All Time".
struct WatchRecord: Hashable, Sendable, Codable, Identifiable {
    let id: String
    let title: String
    /// `.movie` or `.episode`.
    let kind: MediaKind
    let seriesID: String?
    let seriesName: String?
    let runtime: TimeInterval
    let playedAt: Date?
    let playCount: Int
    let genres: [String]
    let year: Int?
    let people: [WatchPerson]

    var isEpisode: Bool { kind == .episode }
    /// The show for an episode, else the title itself.
    var groupKey: String { isEpisode ? (seriesID ?? seriesName ?? id) : id }
    var groupName: String { isEpisode ? (seriesName ?? title) : title }
    var plays: Int { max(1, playCount) }

    init(
        id: String,
        title: String,
        kind: MediaKind,
        seriesID: String?,
        seriesName: String?,
        runtime: TimeInterval,
        playedAt: Date?,
        playCount: Int,
        genres: [String],
        year: Int?,
        people: [WatchPerson]
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.seriesID = seriesID
        self.seriesName = seriesName
        self.runtime = runtime
        self.playedAt = playedAt
        self.playCount = playCount
        self.genres = genres
        self.year = year
        self.people = people
    }

    /// Maps a Jellyfin/Emby item. Returns nil for anything that is not a played movie or episode.
    init?(dto: BaseItemDto) {
        guard let id = dto.id, let name = dto.name else { return nil }
        let kind: MediaKind
        switch dto.type {
        case .movie, .video: kind = .movie
        case .episode: kind = .episode
        default: return nil
        }
        let runtime = dto.runTimeTicks.map(TickClock.seconds(from:)) ?? 0
        let credits = (dto.people ?? []).compactMap { person -> WatchPerson? in
            guard let personID = person.id, let personName = person.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !personName.isEmpty else { return nil }
            switch person.type {
            case .actor, .guestStar:
                return WatchPerson(id: personID, name: personName, isDirector: false, imageTag: person.primaryImageTag)
            case .director:
                return WatchPerson(id: personID, name: personName, isDirector: true, imageTag: person.primaryImageTag)
            default:
                return nil
            }
        }
        // The top-billed cast is who a title is "about"; guest cast would flood the actor ranking.
        let directors = credits.filter(\.isDirector)
        let actors = Array(credits.filter { !$0.isDirector }.prefix(6))
        self.init(
            id: id,
            title: name,
            kind: kind,
            seriesID: dto.seriesID,
            seriesName: dto.seriesName,
            runtime: runtime,
            playedAt: dto.userData?.lastPlayedDate,
            playCount: dto.userData?.playCount ?? 0,
            genres: dto.genres ?? [],
            year: dto.productionYear,
            people: directors + actors
        )
    }
}

/// What the Library page already knows about the whole collection, for the "watched out of" section.
struct WatchLibraryTotals: Equatable, Sendable, Codable {
    var movies = 0
    var shows = 0
    var episodes = 0
    var inProgress = 0
}

// MARK: - Periods

enum WatchPeriod: String, CaseIterable, Identifiable, Sendable {
    case week
    case month
    case year
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: AppLanguage.string("stats.week", default: "Week")
        case .month: AppLanguage.string("stats.month", default: "Month")
        case .year: AppLanguage.string("stats.year", default: "Year")
        case .all: AppLanguage.string("stats.all_time", default: "All Time")
        }
    }

    var sentenceTitle: String {
        switch self {
        case .week: AppLanguage.string("stats.past_week", default: "Past 7 days")
        case .month: AppLanguage.string("stats.past_month", default: "Past 30 days")
        case .year: AppLanguage.string("stats.past_year", default: "Past 12 months")
        case .all: AppLanguage.string("stats.all_time_long", default: "All time")
        }
    }

    /// Length of the rolling window; nil for all time.
    var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .year: 365
        case .all: nil
        }
    }
}

// MARK: - Results

struct WatchRanked: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let seconds: TimeInterval
    /// Titles, episodes or plays behind this row, shown as the detail line.
    let count: Int
    var imageID: String? = nil
    var imageTag: String? = nil
}

struct WatchChartBar: Identifiable, Hashable, Sendable {
    let id: Int
    let label: String
    let seconds: TimeInterval
}

struct WatchHighlight: Identifiable, Hashable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let detail: String
}

struct WatchHabits: Equatable, Sendable {
    /// Monday-first seven bars.
    var weekdays: [WatchChartBar] = []
    /// Morning, afternoon, evening, night.
    var dayParts: [WatchChartBar] = []
    var busiestWeekday: String?
    var favouriteDayPart: String?
    var activeDays = 0
    var averageSecondsPerActiveDay: TimeInterval = 0
    var longestStreak = 0
}

struct WatchTaste: Equatable, Sendable {
    var topGenres: [WatchRanked] = []
    var decades: [WatchRanked] = []
    var summary: String?
}

struct WatchLibraryProgress: Equatable, Sendable {
    var moviesWatched = 0
    var moviesTotal = 0
    var episodesWatched = 0
    var episodesTotal = 0
    var showsStarted = 0
    var showsTotal = 0
    var inProgress = 0
}

struct WatchStatsSummary: Equatable, Sendable {
    var period: WatchPeriod = .week
    var seconds: TimeInterval = 0
    var episodes = 0
    var shows = 0
    var movies = 0
    /// Change in watch time against the window before this one; nil for all time or no earlier data.
    var changeVersusPrevious: Double?
    var chart: [WatchChartBar] = []
    var habits = WatchHabits()
    var topShows: [WatchRanked] = []
    var topMovies: [WatchRanked] = []
    var topGenres: [WatchRanked] = []
    var topActors: [WatchRanked] = []
    var topDirectors: [WatchRanked] = []
    var taste = WatchTaste()
    var onRepeat: [WatchRanked] = []
    var highlights: [WatchHighlight] = []
    var library = WatchLibraryProgress()

    var isEmpty: Bool { episodes == 0 && movies == 0 }
}

// MARK: - Engine

enum WatchStatsEngine {
    /// Everything for one period. Pure: the same records, date and calendar always give the same answer.
    static func summary(
        records: [WatchRecord],
        totals: WatchLibraryTotals,
        period: WatchPeriod,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> WatchStatsSummary {
        var cal = calendar
        cal.firstWeekday = 2

        let window = windowRange(period, now: now, calendar: cal)
        let inWindow = records.filter { record in
            guard let window else { return true }
            guard let playedAt = record.playedAt else { return false }
            return playedAt >= window.start && playedAt <= window.end
        }

        var result = WatchStatsSummary(period: period)
        result.seconds = inWindow.reduce(0) { $0 + seconds(of: $1, period: period) }
        result.episodes = inWindow.filter(\.isEpisode).count
        result.movies = inWindow.filter { !$0.isEpisode }.count
        result.shows = Set(inWindow.filter(\.isEpisode).map(\.groupKey)).count

        if let window, let days = period.days {
            let previous = records.filter { record in
                guard let playedAt = record.playedAt else { return false }
                let start = cal.date(byAdding: .day, value: -days, to: window.start) ?? window.start
                return playedAt >= start && playedAt < window.start
            }
            let before = previous.reduce(0) { $0 + seconds(of: $1, period: period) }
            if before > 0 { result.changeVersusPrevious = (result.seconds - before) / before }
        }

        result.chart = chart(for: inWindow, period: period, now: now, calendar: cal)
        result.habits = habits(for: inWindow, period: period, calendar: cal)
        result.topShows = rankedShows(inWindow, period: period)
        result.topMovies = rankedMovies(inWindow, period: period)
        result.topGenres = rankedGenres(inWindow, period: period)
        result.topActors = rankedPeople(inWindow, directors: false, period: period)
        result.topDirectors = rankedPeople(inWindow, directors: true, period: period)
        result.taste = taste(from: inWindow, genres: result.topGenres, period: period)
        // Rewatches only exist as a count on the title, so this ranks the whole library, not the window.
        result.onRepeat = onRepeat(records)
        result.highlights = highlights(for: inWindow, period: period, calendar: cal, habits: result.habits)
        result.library = libraryProgress(records: records, totals: totals)
        return result
    }

    // MARK: Windows and weights

    private static func windowRange(_ period: WatchPeriod, now: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        guard let days = period.days else { return nil }
        let startOfToday = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: startOfToday) else { return nil }
        return (start, now)
    }

    /// A title counts once per window. In all time, every recorded play counts.
    private static func seconds(of record: WatchRecord, period: WatchPeriod) -> TimeInterval {
        record.runtime * Double(period == .all ? record.plays : 1)
    }

    // MARK: Chart

    private static func chart(
        for records: [WatchRecord],
        period: WatchPeriod,
        now: Date,
        calendar: Calendar
    ) -> [WatchChartBar] {
        switch period {
        case .week, .month:
            let days = period.days ?? 7
            let today = calendar.startOfDay(for: now)
            var buckets: [Date: TimeInterval] = [:]
            for record in records {
                guard let playedAt = record.playedAt else { continue }
                buckets[calendar.startOfDay(for: playedAt), default: 0] += seconds(of: record, period: period)
            }
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.setLocalizedDateFormatFromTemplate(period == .week ? "EEE" : "d")
            return (0..<days).compactMap { offset -> WatchChartBar? in
                guard let day = calendar.date(byAdding: .day, value: -(days - 1 - offset), to: today) else { return nil }
                return WatchChartBar(id: offset, label: formatter.string(from: day), seconds: buckets[day] ?? 0)
            }
        case .year:
            let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? now
            var buckets: [Date: TimeInterval] = [:]
            for record in records {
                guard let playedAt = record.playedAt, let month = calendar.dateInterval(of: .month, for: playedAt)?.start else { continue }
                buckets[month, default: 0] += seconds(of: record, period: period)
            }
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.setLocalizedDateFormatFromTemplate("MMM")
            return (0..<12).compactMap { offset -> WatchChartBar? in
                guard let month = calendar.date(byAdding: .month, value: -(11 - offset), to: thisMonth) else { return nil }
                return WatchChartBar(id: offset, label: formatter.string(from: month), seconds: buckets[month] ?? 0)
            }
        case .all:
            var buckets: [Int: TimeInterval] = [:]
            for record in records {
                guard let playedAt = record.playedAt else { continue }
                buckets[calendar.component(.year, from: playedAt), default: 0] += seconds(of: record, period: period)
            }
            guard let first = buckets.keys.min() else { return [] }
            let last = calendar.component(.year, from: now)
            return (first...max(first, last)).enumerated().map { index, year in
                WatchChartBar(id: index, label: String(year), seconds: buckets[year] ?? 0)
            }
        }
    }

    // MARK: Habits

    private static func habits(for records: [WatchRecord], period: WatchPeriod, calendar: Calendar) -> WatchHabits {
        var weekday = [TimeInterval](repeating: 0, count: 7)
        var dayPart = [TimeInterval](repeating: 0, count: 4)
        var activeDays = Set<Date>()
        var total: TimeInterval = 0
        for record in records {
            guard let playedAt = record.playedAt else { continue }
            let value = seconds(of: record, period: period)
            total += value
            // Monday-first: Calendar weekdays run Sunday = 1.
            weekday[(calendar.component(.weekday, from: playedAt) + 5) % 7] += value
            dayPart[dayPartIndex(calendar.component(.hour, from: playedAt))] += value
            activeDays.insert(calendar.startOfDay(for: playedAt))
        }
        let weekdayNames = calendar.standaloneWeekdaySymbols
        let mondayFirst = (0..<7).map { weekdayNames[($0 + 1) % 7] }
        let shortNames = calendar.shortStandaloneWeekdaySymbols
        let mondayShort = (0..<7).map { shortNames[($0 + 1) % 7] }
        let partNames = [
            AppLanguage.string("stats.morning", default: "Morning"),
            AppLanguage.string("stats.afternoon", default: "Afternoon"),
            AppLanguage.string("stats.evening", default: "Evening"),
            AppLanguage.string("stats.night", default: "Night")
        ]
        var habits = WatchHabits()
        habits.weekdays = (0..<7).map { WatchChartBar(id: $0, label: mondayShort[$0], seconds: weekday[$0]) }
        habits.dayParts = (0..<4).map { WatchChartBar(id: $0, label: partNames[$0], seconds: dayPart[$0]) }
        if total > 0 {
            habits.busiestWeekday = weekday.indices.max(by: { weekday[$0] < weekday[$1] }).map { mondayFirst[$0] }
            habits.favouriteDayPart = dayPart.indices.max(by: { dayPart[$0] < dayPart[$1] }).map { partNames[$0] }
        }
        habits.activeDays = activeDays.count
        habits.averageSecondsPerActiveDay = activeDays.isEmpty ? 0 : total / Double(activeDays.count)
        habits.longestStreak = longestStreak(of: activeDays, calendar: calendar)
        return habits
    }

    /// 5–12 morning, 12–17 afternoon, 17–22 evening, 22–5 night.
    private static func dayPartIndex(_ hour: Int) -> Int {
        switch hour {
        case 5..<12: 0
        case 12..<17: 1
        case 17..<22: 2
        default: 3
        }
    }

    private static func longestStreak(of days: Set<Date>, calendar: Calendar) -> Int {
        let sorted = days.sorted()
        guard var previous = sorted.first else { return 0 }
        var best = 1
        var current = 1
        for day in sorted.dropFirst() {
            if calendar.dateComponents([.day], from: previous, to: day).day == 1 {
                current += 1
            } else {
                current = 1
            }
            best = max(best, current)
            previous = day
        }
        return best
    }

    // MARK: Rankings

    private static func rankedShows(_ records: [WatchRecord], period: WatchPeriod) -> [WatchRanked] {
        var seconds: [String: TimeInterval] = [:]
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        var images: [String: String] = [:]
        for record in records where record.isEpisode {
            let key = record.groupKey
            seconds[key, default: 0] += Self.seconds(of: record, period: period)
            counts[key, default: 0] += 1
            names[key] = record.groupName
            images[key] = record.seriesID
        }
        return top(seconds, counts: counts, names: names, images: images)
    }

    private static func rankedMovies(_ records: [WatchRecord], period: WatchPeriod) -> [WatchRanked] {
        var seconds: [String: TimeInterval] = [:]
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for record in records where !record.isEpisode {
            seconds[record.id, default: 0] += Self.seconds(of: record, period: period)
            counts[record.id] = period == .all ? record.plays : 1
            names[record.id] = record.title
        }
        return top(seconds, counts: counts, names: names, images: names.keys.reduce(into: [:]) { $0[$1] = $1 })
    }

    private static func rankedGenres(_ records: [WatchRecord], period: WatchPeriod) -> [WatchRanked] {
        var seconds: [String: TimeInterval] = [:]
        var counts: [String: Int] = [:]
        for record in records {
            for genre in Set(record.genres) {
                seconds[genre, default: 0] += Self.seconds(of: record, period: period)
                counts[genre, default: 0] += 1
            }
        }
        return top(seconds, counts: counts, names: seconds.keys.reduce(into: [:]) { $0[$1] = $1 }, images: [:], limit: 8)
    }

    private static func rankedPeople(_ records: [WatchRecord], directors: Bool, period: WatchPeriod) -> [WatchRanked] {
        var seconds: [String: TimeInterval] = [:]
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        var tags: [String: String] = [:]
        for record in records {
            // One credit per title, so a person listed twice on a title is not counted twice.
            var seen = Set<String>()
            for person in record.people where person.isDirector == directors && seen.insert(person.id).inserted {
                seconds[person.id, default: 0] += Self.seconds(of: record, period: period)
                counts[person.id, default: 0] += 1
                names[person.id] = person.name
                if let tag = person.imageTag { tags[person.id] = tag }
            }
        }
        var ranked = top(seconds, counts: counts, names: names, images: names.keys.reduce(into: [:]) { $0[$1] = $1 })
        ranked = ranked.map { row in
            var row = row
            row.imageTag = tags[row.id]
            return row
        }
        return ranked
    }

    private static func top(
        _ seconds: [String: TimeInterval],
        counts: [String: Int],
        names: [String: String],
        images: [String: String],
        limit: Int = 5
    ) -> [WatchRanked] {
        seconds
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return (names[lhs.key] ?? "") < (names[rhs.key] ?? "")
            }
            .prefix(limit)
            .compactMap { key, value in
                guard let name = names[key] else { return nil }
                return WatchRanked(id: key, name: name, seconds: value, count: counts[key] ?? 0, imageID: images[key])
            }
    }

    private static func onRepeat(_ records: [WatchRecord]) -> [WatchRanked] {
        var seen = Set<String>()
        return records
            .filter { $0.playCount > 1 && !$0.isEpisode }
            .sorted { lhs, rhs in
                if lhs.playCount != rhs.playCount { return lhs.playCount > rhs.playCount }
                return (lhs.playedAt ?? .distantPast) > (rhs.playedAt ?? .distantPast)
            }
            .filter { seen.insert($0.id).inserted }
            .prefix(8)
            .map { WatchRanked(id: $0.id, name: $0.title, seconds: $0.runtime * Double($0.playCount), count: $0.playCount, imageID: $0.id) }
    }

    // MARK: Taste

    private static func taste(from records: [WatchRecord], genres: [WatchRanked], period: WatchPeriod) -> WatchTaste {
        var seconds: [Int: TimeInterval] = [:]
        var counts: [Int: Int] = [:]
        for record in records {
            guard let year = record.year, year > 1800 else { continue }
            let decade = year / 10 * 10
            seconds[decade, default: 0] += Self.seconds(of: record, period: period)
            counts[decade, default: 0] += 1
        }
        let decades = seconds
            .sorted { $0.key > $1.key }
            .map { WatchRanked(id: "\($0.key)", name: "\($0.key)s", seconds: $0.value, count: counts[$0.key] ?? 0) }

        var taste = WatchTaste(topGenres: Array(genres.prefix(5)), decades: decades)
        let leading = genres.prefix(3).map(\.name)
        let favouriteDecade = decades.max { $0.seconds < $1.seconds }
        if !leading.isEmpty {
            let genreText = ListFormatter.localizedString(byJoining: leading)
            if let favouriteDecade, decades.count > 1 {
                taste.summary = String(
                    format: AppLanguage.string("stats.taste_with_decade", default: "You lean toward %@, with a soft spot for the %@."),
                    genreText,
                    favouriteDecade.name
                )
            } else {
                taste.summary = String(
                    format: AppLanguage.string("stats.taste", default: "You lean toward %@."),
                    genreText
                )
            }
        }
        return taste
    }

    // MARK: Highlights

    private static func highlights(
        for records: [WatchRecord],
        period: WatchPeriod,
        calendar: Calendar,
        habits: WatchHabits
    ) -> [WatchHighlight] {
        guard !records.isEmpty else { return [] }
        var items: [WatchHighlight] = []

        var perDay: [Date: (seconds: TimeInterval, episodes: Int)] = [:]
        for record in records {
            guard let playedAt = record.playedAt else { continue }
            let day = calendar.startOfDay(for: playedAt)
            var entry = perDay[day] ?? (0, 0)
            entry.seconds += seconds(of: record, period: period)
            if record.isEpisode { entry.episodes += 1 }
            perDay[day] = entry
        }
        if let busiest = perDay.max(by: { $0.value.seconds < $1.value.seconds }) {
            items.append(WatchHighlight(
                id: "busiest",
                symbol: "flame.fill",
                title: AppLanguage.string("stats.busiest_day", default: "Busiest day"),
                detail: "\(busiest.key.formatted(.dateTime.month(.abbreviated).day())) · \(WatchFormat.duration(busiest.value.seconds))"
            ))
        }
        if let binge = perDay.max(by: { $0.value.episodes < $1.value.episodes }), binge.value.episodes >= 3 {
            items.append(WatchHighlight(
                id: "binge",
                symbol: "tv.fill",
                title: AppLanguage.string("stats.biggest_binge", default: "Biggest binge"),
                detail: String(
                    format: AppLanguage.string("stats.episodes_in_a_day", default: "%d episodes on %@"),
                    binge.value.episodes,
                    binge.key.formatted(.dateTime.month(.abbreviated).day())
                )
            ))
        }
        if habits.longestStreak >= 2 {
            items.append(WatchHighlight(
                id: "streak",
                symbol: "calendar.badge.checkmark",
                title: AppLanguage.string("stats.longest_streak", default: "Longest streak"),
                detail: String(format: AppLanguage.string("stats.days_in_a_row", default: "%d days in a row"), habits.longestStreak)
            ))
        }
        if let longest = records.filter({ !$0.isEpisode }).max(by: { $0.runtime < $1.runtime }), longest.runtime > 0 {
            items.append(WatchHighlight(
                id: "longest",
                symbol: "film.fill",
                title: AppLanguage.string("stats.longest_movie", default: "Longest movie"),
                detail: "\(longest.title) · \(WatchFormat.duration(longest.runtime))"
            ))
        }
        if let day = habits.busiestWeekday {
            items.append(WatchHighlight(
                id: "weekday",
                symbol: "sun.max.fill",
                title: AppLanguage.string("stats.favourite_day", default: "Favourite day"),
                detail: day
            ))
        }
        if let part = habits.favouriteDayPart {
            items.append(WatchHighlight(
                id: "daypart",
                symbol: "moon.stars.fill",
                title: AppLanguage.string("stats.watching_time", default: "Usually watching"),
                detail: part
            ))
        }
        return items
    }

    // MARK: Library

    private static func libraryProgress(records: [WatchRecord], totals: WatchLibraryTotals) -> WatchLibraryProgress {
        WatchLibraryProgress(
            moviesWatched: Set(records.filter { !$0.isEpisode }.map(\.id)).count,
            moviesTotal: totals.movies,
            episodesWatched: Set(records.filter(\.isEpisode).map(\.id)).count,
            episodesTotal: totals.episodes,
            showsStarted: Set(records.filter(\.isEpisode).map(\.groupKey)).count,
            showsTotal: totals.shows,
            inProgress: totals.inProgress
        )
    }
}

// MARK: - Formatting

enum WatchFormat {
    /// "42 min", "6 h 20 min", "112 h".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(max(0, minutes)) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 100 || rest == 0 { return "\(hours) h" }
        return "\(hours) h \(rest) min"
    }

    static func hours(_ seconds: TimeInterval) -> String {
        let hours = seconds / 3600
        if hours >= 100 { return Int(hours.rounded()).formatted() }
        return hours.formatted(.number.precision(.fractionLength(0...1)))
    }

    static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }
}

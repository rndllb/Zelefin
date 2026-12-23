#if os(iOS) && !targetEnvironment(macCatalyst)
import Foundation
import WidgetKit

/// Feeds the Stats and Sessions widgets.
@MainActor
enum ExtraWidgetsPublisher {
    static let sessionsKind = "app.zelefin.client.sessions"
    private static var running: Task<Void, Never>?

    static func publish(session: SessionStore) {
        running?.cancel()
        let library = session.isSignedIn && !session.isReviewDemo ? session.library : nil
        publishSessions(library)
        running = Task {
            if let library {
                let stats = await stats(library: library, session: session)
                guard !Task.isCancelled else { return }
                // A failed load keeps the last figures.
                stats?.save()
            } else {
                StatsSnapshot.remove()
            }
            WidgetCenter.shared.reloadTimelines(ofKind: StatsSnapshot.kind)
        }
    }

    private static func publishSessions(_ library: (any LibraryServing)?) {
        let source = library.flatMap(source(for:))
        if source != SessionsSource.load() {
            // Another account or server: the old list is not this one's.
            SessionsSnapshot(problem: source == nil && library != nil
                ? "This server doesn’t share its sessions." : nil).save()
        }
        SessionsSource.store(source)
        WidgetCenter.shared.reloadTimelines(ofKind: sessionsKind)
    }

    private static func source(for library: any LibraryServing) -> SessionsSource? {
        let kind: SessionsSource.Kind
        let url: URL?
        let headers: [String: String]
        if let jellyfin = library as? JellyfinLibraryClient {
            guard let token = jellyfin.client.accessToken else { return nil }
            kind = .jellyfin
            url = ServerURL.resolve(base: jellyfin.client.configuration.url, path: "/Sessions?activeWithinSeconds=960")
            headers = ["Authorization": "MediaBrowser Token=\"\(token)\""]
        } else if let emby = library as? EmbyLibraryClient {
            kind = .emby
            url = ServerURL.resolve(base: emby.api.serverURL, path: "/Sessions")
            headers = ["X-Emby-Token": emby.api.accessToken]
        } else if let evey = library as? EveyLibraryClient {
            kind = .evey
            url = evey.api.url("/api/v1/admin/sessions/active")
            headers = ["Authorization": "Bearer \(evey.api.accessToken)"]
        } else {
            return nil
        }
        guard let url else { return nil }
        var request = URLRequest(url: url)
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        AccessGateway.apply(&request)
        return SessionsSource(kind: kind, url: url, headers: request.allHTTPHeaderFields ?? headers)
    }

    private static func stats(library: any LibraryServing, session: SessionStore) async -> StatsSnapshot? {
        if let evey = library as? EveyLibraryClient {
            // Evey keeps its own figures, and has no week view.
            guard let mine = try? await evey.myStats() else { return nil }
            return StatsSnapshot(
                period: "All time",
                watched: EveyMyStats.watched(mine.watchTime),
                figures: [
                    .init(value: mine.plays.formatted(), label: "Plays"),
                    .init(value: mine.titles.formatted(), label: "Titles"),
                    .init(value: mine.favouriteGenre, label: "Top genre")
                ],
                bars: mine.months.suffix(6).map {
                    .init(label: $0.id.formatted(.dateTime.month(.abbreviated)), value: $0.hours)
                }
            )
        }
        let loader = WatchStatsLoader.shared
        await loader.load(session: session)
        guard loader.hasLoaded else { return nil }
        let week = WatchStatsEngine.summary(records: loader.records, totals: loader.totals, period: .week)
        return StatsSnapshot(
            period: "Past 7 days",
            watched: WatchFormat.duration(week.seconds),
            figures: [
                .init(value: week.movies.formatted(), label: week.movies == 1 ? "Movie" : "Movies"),
                .init(value: week.episodes.formatted(), label: week.episodes == 1 ? "Episode" : "Episodes"),
                .init(value: week.habits.activeDays.formatted(), label: week.habits.activeDays == 1 ? "Day" : "Days")
            ],
            bars: week.chart.map { .init(label: $0.label, value: $0.seconds / 3600) }
        )
    }
}
#endif

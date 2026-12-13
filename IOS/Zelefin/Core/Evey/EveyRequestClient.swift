import Foundation

/// Evey's own request system, dressed as the request service Search and Discover already draw.
/// It takes the place of Seerr and Ombi whenever an Evey account is signed in.
struct EveyRequestClient: RequestServiceClient {
    let api: EveyAPI

    var service: RequestService { .evey }
    var choosesDownloadServer: Bool { false }
    /// Evey is asked for a show as a whole; it has no season list to pick from.
    var requestsWholeShows: Bool { true }

    // MARK: Wire format

    private struct Entry: Decodable {
        var provider: String?
        var providerId: String?
        var mediaType: String?
        var title: String?
        var year: Int?
        var posterUrl: String?
        var overview: String?
        var releaseDate: String?
        var rating: Double?
        var inLibrary: Bool?
        var status: String?
    }

    private struct Results: Decodable { var results: [Entry]? }
    private struct Requests: Decodable { var items: [Entry]? }
    private struct Me: Decodable { var username: String? }

    /// What search last said about each title. A request sends these details back, and the client
    /// is made fresh for every screen, so they live here.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String: Entry] = [:]

        subscript(key: String) -> Entry? {
            get {
                lock.lock()
                defer { lock.unlock() }
                return entries[key]
            }
            set {
                lock.lock()
                defer { lock.unlock() }
                entries[key] = newValue
            }
        }
    }

    private static let cache = Cache()

    private func key(_ kind: SeerrTitle.Kind, _ tmdbID: Int) -> String {
        "\(api.serverURL.absoluteString)|\(kind.rawValue)|\(tmdbID)"
    }

    private func title(_ entry: Entry, kind: SeerrTitle.Kind, requested: Set<String>) -> SeerrTitle? {
        guard let tmdbID = entry.providerId.flatMap(Int.init), let name = entry.title else { return nil }
        var kept = entry
        kept.mediaType = kind.rawValue
        Self.cache[key(kind, tmdbID)] = kept
        let availability: SeerrTitle.Availability = if entry.inLibrary == true {
            .available
        } else if requested.contains("\(kind.rawValue)-\(tmdbID)") {
            .pending
        } else {
            .missing
        }
        return SeerrTitle(
            tmdbID: tmdbID,
            kind: kind,
            name: name,
            year: entry.year.flatMap { $0 > 0 ? $0 : nil },
            overview: entry.overview,
            posterURL: entry.posterUrl.flatMap(URL.init(string:)),
            availability: availability
        )
    }

    // MARK: Reading

    private func myRequests() async throws -> [Entry] {
        try await api.decode(Requests.self, "/api/v1/media-requests").items ?? []
    }

    /// Requests still waiting or accepted, so a title isn't offered twice. A rejected one can be asked again.
    private func requestedKeys(_ requests: [Entry]) -> Set<String> {
        Set(requests.filter { $0.status != "rejected" }.compactMap { entry in
            guard let type = entry.mediaType, let id = entry.providerId else { return nil }
            return "\(type)-\(id)"
        })
    }

    private func search(term: String, kind: SeerrTitle.Kind) async throws -> [Entry] {
        try await api.decode(Results.self, "/api/v1/media-requests/search", query: [
            ("mediaType", kind.rawValue), ("query", term)
        ]).results ?? []
    }

    func search(term: String) async throws -> [SeerrTitle] {
        async let movies = search(term: term, kind: .movie)
        async let shows = search(term: term, kind: .tv)
        let requested = requestedKeys((try? await myRequests()) ?? [])
        let movieTitles = try await movies.compactMap { title($0, kind: .movie, requested: requested) }
        let showTitles = try await shows.compactMap { title($0, kind: .tv, requested: requested) }
        // Alternate the two, so neither buries the other.
        var mixed: [SeerrTitle] = []
        for index in 0 ..< max(movieTitles.count, showTitles.count) {
            if index < movieTitles.count { mixed.append(movieTitles[index]) }
            if index < showTitles.count { mixed.append(showTitles[index]) }
        }
        return mixed
    }

    private func recentRequests() async throws -> [SeerrTitle] {
        let requests = try await myRequests()
        let requested = requestedKeys(requests)
        return requests.compactMap { entry in
            guard let kind = entry.mediaType.flatMap(SeerrTitle.Kind.init(rawValue:)) else { return nil }
            return title(entry, kind: kind, requested: requested)
        }
    }

    /// Evey offers no trending or popular lists to request from, only what was already asked for.
    func discoverHome() async -> SeerrDiscoverHome {
        var home = SeerrDiscoverHome()
        home.recentRequests = (try? await recentRequests()) ?? []
        return home
    }

    func discover(_ query: SeerrDiscoverQuery, page: Int) async throws -> SeerrDiscoverPage {
        let titles = query == .requests && page == 1 ? try await recentRequests() : []
        return SeerrDiscoverPage(titles: titles, page: page, totalPages: 1)
    }

    func requestStatus(for title: SeerrTitle) async throws -> SeerrTitle {
        var current = title
        guard current.availability != .available else { return current }
        let requested = requestedKeys(try await myRequests())
        if requested.contains("\(title.kind.rawValue)-\(title.tmdbID)") { current.availability = .pending }
        return current
    }

    func currentUser() async throws -> SeerrUser {
        let me = try await api.decode(Me.self, "/api/v1/users/me")
        return SeerrUser(username: me.username, permissions: 0)
    }

    func titleDetails(for title: SeerrTitle) async throws -> RequestTitleDetails {
        let entry = Self.cache[key(title.kind, title.tmdbID)]
        var details = RequestTitleDetails()
        details.posterURL = title.posterURL
        details.overview = title.overview
        details.releaseDate = entry?.releaseDate.flatMap { text in
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy-MM-dd"
            return format.date(from: String(text.prefix(10)))
        }
        details.voteAverage = entry?.rating
        return details
    }

    func webURL(for title: SeerrTitle) -> URL? { nil }

    // MARK: Requesting

    func request(_ draft: SeerrRequestDraft) async throws {
        guard let entry = Self.cache[key(draft.kind, draft.tmdbID)], let name = entry.title else {
            throw ZelefinError.server("Search for this title again, then request it.")
        }
        var body: [String: Any] = [
            "mediaType": draft.kind.rawValue,
            "provider": entry.provider ?? "tmdb",
            "providerId": String(draft.tmdbID),
            "title": name
        ]
        if let year = entry.year { body["year"] = year }
        if let poster = entry.posterUrl { body["posterUrl"] = poster }
        if let overview = entry.overview { body["overview"] = overview }
        if let released = entry.releaseDate { body["releaseDate"] = released }
        if let rating = entry.rating { body["rating"] = rating }
        _ = try await api.data("POST", "/api/v1/media-requests", body: api.json(body))
    }

    // MARK: Left to Evey's own admin pages

    private var adminOnly: ZelefinError { .server("Manage requests in Evey's admin pages.") }

    func radarrServers() async throws -> [SeerrServiceServer] { [] }
    func sonarrServers() async throws -> [SeerrServiceServer] { [] }
    func radarrDetails(id: Int) async throws -> SeerrServiceDetails { throw adminOnly }
    func sonarrDetails(id: Int) async throws -> SeerrServiceDetails { throw adminOnly }
    func tvDetails(id: Int) async throws -> SeerrTvDetails { SeerrTvDetails(id: id, name: nil, seasons: [], mediaInfo: nil) }
    func requestDetails(id: Int) async throws -> SeerrStoredRequest { throw adminOnly }
    func approveRequest(id: Int, draft: SeerrRequestDraft) async throws { throw adminOnly }
    func declineRequest(id: Int, kind: SeerrTitle.Kind) async throws { throw adminOnly }
}

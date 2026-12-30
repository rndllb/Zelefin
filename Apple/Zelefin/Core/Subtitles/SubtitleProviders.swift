import Foundation

enum SubtitleProvider: String, CaseIterable, Identifiable, Sendable {
    case openSubtitles
    case subDL
    case subSource
    case subvault

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openSubtitles: "OpenSubtitles"
        case .subDL: "SubDL"
        case .subSource: "SubSource"
        case .subvault: "Subvault"
        }
    }
}

/// Keys and the Subvault switch. OpenSubtitles keeps its own sign-in.
enum SubtitleProviderStore {
    private static let secrets = SecretStore()
    private static let subvaultKey = "zelefin.subtitles.subvault"

    static func key(for provider: SubtitleProvider) -> String? {
        let account: String
        switch provider {
        case .subDL: account = "subdl.key"
        case .subSource: account = "subsource.key"
        case .openSubtitles, .subvault: return nil
        }
        let key = secrets.load(account: account)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return key.isEmpty ? nil : key
    }

    static func saveKey(_ key: String, for provider: SubtitleProvider) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .subDL: secrets.save(trimmed, account: "subdl.key")
        case .subSource: secrets.save(trimmed, account: "subsource.key")
        case .openSubtitles, .subvault: break
        }
    }

    /// Asks the service whether it accepts the key, and keeps it only then.
    static func checkAndSaveKey(_ key: String, for provider: SubtitleProvider) async throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        switch provider {
        case .subDL: try await SubDLClient.check(key: trimmed)
        case .subSource: try await SubSourceClient.check(key: trimmed)
        case .openSubtitles, .subvault: return
        }
        saveKey(trimmed, for: provider)
    }

    static func removeKey(for provider: SubtitleProvider) {
        switch provider {
        case .subDL: secrets.delete(account: "subdl.key")
        case .subSource: secrets.delete(account: "subsource.key")
        case .openSubtitles, .subvault: break
        }
    }

    /// Subvault needs no account, so it starts on.
    static var subvaultEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: subvaultKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: subvaultKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: subvaultKey) }
    }

    static func isReady(_ provider: SubtitleProvider) -> Bool {
        switch provider {
        case .openSubtitles: OpenSubtitlesAPI().apiKey != nil
        case .subDL, .subSource: key(for: provider) != nil
        case .subvault: subvaultEnabled
        }
    }

    static var ready: [SubtitleProvider] { SubtitleProvider.allCases.filter(isReady) }
}

enum SubtitleLanguage {
    static func subDL(_ code: String) -> String {
        switch code {
        case "pt": "PT,BR_PT"
        case "zh": "ZH,ZH_BG"
        case "nb": "NO"
        default: code.uppercased()
        }
    }

    static func subSource(_ code: String) -> [String] {
        switch code {
        case "en": ["english"]
        case "es": ["spanish"]
        case "fr": ["french"]
        case "de": ["german"]
        case "it": ["italian"]
        case "pt": ["portuguese", "brazilian_portuguese"]
        case "nl": ["dutch"]
        case "sv": ["swedish"]
        case "nb": ["norwegian"]
        case "da": ["danish"]
        case "fi": ["finnish"]
        case "pl": ["polish"]
        case "cs": ["czech"]
        case "hu": ["hungarian"]
        case "ro": ["romanian"]
        case "el": ["greek"]
        case "tr": ["turkish"]
        case "ru": ["russian"]
        case "uk": ["ukrainian"]
        case "ar": ["arabic"]
        case "he": ["hebrew"]
        case "hi": ["hindi"]
        case "ja": ["japanese"]
        case "ko": ["korean"]
        case "zh": ["chinese_bg_code", "big_5_code"]
        default: [code]
        }
    }

    static func subvault(_ code: String) -> [String] {
        switch code {
        case "pt": ["Portuguese", "Portuguese (Brazilian)"]
        case "zh": ["Chinese (Simplified)", "Chinese (Traditional)"]
        case "es": ["Spanish", "Spanish (Latin America)"]
        case "nb": ["Norwegian"]
        default:
            [Locale(identifier: "en").localizedString(forLanguageCode: code)?.localizedCapitalized ?? code]
        }
    }
}

enum SubDLClient {
    static func check(key: String) async throws {
        var components = URLComponents(string: "https://api.subdl.com/api/v1/me")!
        components.queryItems = [URLQueryItem(name: "api_key", value: key)]
        let (_, status) = try await SubtitleHTTP.get(components.url!, headers: [:])
        if status == 401 || status == 403 {
            throw ZelefinError.server("SubDL didn't accept that API key.")
        }
        guard (200..<300).contains(status) else {
            throw ZelefinError.server("SubDL answered \(status).")
        }
    }

    static func search(_ item: MediaItem, language: String, fileName: String?) async throws -> [RemoteSubtitleMatch] {
        guard let key = SubtitleProviderStore.key(for: .subDL) else { return [] }
        var query = [
            "api_key": key,
            "languages": SubtitleLanguage.subDL(language),
            "subs_per_page": "30",
            "unpack": "1",
            "releases": "1",
            "client": "custom_integration",
        ]
        if item.kind == .episode {
            guard let series = item.seriesName, !series.isEmpty else { return [] }
            query["film_name"] = series
            query["type"] = "tv"
            if let season = item.seasonIndex { query["season_number"] = String(season) }
            if let episode = item.episodeIndex { query["episode_number"] = String(episode) }
        } else if let imdb = imdbID(item.imdbID) {
            query["imdb_id"] = imdb
            query["type"] = "movie"
        } else if let tmdb = item.tmdbID {
            query["tmdb_id"] = String(tmdb)
            query["type"] = "movie"
        } else {
            query["film_name"] = item.name
            query["type"] = "movie"
            if let year = item.year { query["year"] = String(year) }
        }
        if let fileName, !fileName.isEmpty, query["imdb_id"] == nil, item.kind != .episode {
            query["file_name"] = fileName
        }
        var components = URLComponents(string: "https://api.subdl.com/api/v1/subtitles")!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, status) = try await SubtitleHTTP.get(components.url!, headers: [:])
        guard (200..<300).contains(status) else {
            throw ZelefinError.server(SubtitleHTTP.message(data) ?? "SubDL answered \(status).")
        }
        return try matches(in: data, season: item.seasonIndex, episode: item.episodeIndex)
    }

    static func matches(in data: Data, season: Int?, episode: Int?) throws -> [RemoteSubtitleMatch] {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        if root["status"] as? Bool == false {
            throw ZelefinError.server((root["error"] as? String) ?? (root["message"] as? String) ?? "SubDL didn't return subtitles.")
        }
        let rows = root["subtitles"] as? [[String: Any]] ?? []
        var matches: [RemoteSubtitleMatch] = []
        for row in rows {
            let unpacked = row["unpack_files"] as? [[String: Any]] ?? []
            let episodeFiles = unpacked.filter { file in
                guard let episode else { return true }
                let number = int(file["episode"])
                let fileSeason = int(file["season"])
                if let season, let fileSeason, fileSeason != season { return false }
                return number == nil || number == episode
            }
            if !episodeFiles.isEmpty {
                for file in episodeFiles {
                    guard let path = file["url"] as? String, path.hasPrefix("/subtitle/") else { continue }
                    let title = text(file["release_name"]) ?? text(file["name"]) ?? text(row["release_name"]) ?? "Subtitle"
                    matches.append(match(id: path, title: title, hi: file["hi"] as? Bool ?? row["hi"] as? Bool, downloads: 0))
                }
                continue
            }
            if row["full_season"] as? Bool == true, episode != nil, unpacked.isEmpty { continue }
            if let season, let rowSeason = int(row["season"]), rowSeason != season { continue }
            if let episode, let rowEpisode = int(row["episode"]), rowEpisode != episode, row["full_season"] as? Bool != true { continue }
            guard let path = row["url"] as? String, path.hasPrefix("/subtitle/") else { continue }
            let title = text(row["release_name"]) ?? text(row["name"]) ?? "Subtitle"
            matches.append(match(id: path, title: title, hi: row["hi"] as? Bool, downloads: 0))
        }
        return matches
    }

    static func download(path: String) async throws -> Data {
        guard path.hasPrefix("/subtitle/"), let url = URL(string: "https://dl.subdl.com\(path)") else {
            throw ZelefinError.server("That subtitle can't be downloaded.")
        }
        var headers: [String: String] = [:]
        if let key = SubtitleProviderStore.key(for: .subDL) { headers["x-api-key"] = key }
        let (data, status) = try await SubtitleHTTP.get(url, headers: headers)
        guard status == 200, !data.isEmpty else {
            throw ZelefinError.server("SubDL didn't send the file. Try again.")
        }
        return data
    }

    private static func match(id: String, title: String, hi: Bool?, downloads: Int) -> RemoteSubtitleMatch {
        var detail = ["SubDL"]
        if hi == true { detail.append("SDH") }
        return RemoteSubtitleMatch(id: "subdl|\(id)", title: title, detail: detail.joined(separator: " · "), isHashMatch: false, downloadCount: downloads)
    }
}

enum SubSourceClient {
    static func check(key: String) async throws {
        var components = URLComponents(string: "https://api.subsource.net/api/v1/movies/search")!
        components.queryItems = [
            URLQueryItem(name: "searchType", value: "text"),
            URLQueryItem(name: "q", value: "Inception"),
            URLQueryItem(name: "type", value: "movie"),
        ]
        let (data, status) = try await SubtitleHTTP.get(components.url!, headers: ["X-API-Key": key])
        if status == 401 || status == 403 {
            throw ZelefinError.server("SubSource didn't accept that API key.")
        }
        guard (200..<300).contains(status) else {
            throw ZelefinError.server(SubtitleHTTP.message(data) ?? "SubSource answered \(status).")
        }
    }

    static func search(_ item: MediaItem, language: String) async throws -> [RemoteSubtitleMatch] {
        guard let key = SubtitleProviderStore.key(for: .subSource) else { return [] }
        guard let movieID = try await movieID(for: item, key: key) else { return [] }
        var found: [RemoteSubtitleMatch] = []
        for code in SubtitleLanguage.subSource(language) {
            var components = URLComponents(string: "https://api.subsource.net/api/v1/subtitles")!
            components.queryItems = [
                URLQueryItem(name: "movieId", value: String(movieID)),
                URLQueryItem(name: "language", value: code),
                URLQueryItem(name: "limit", value: "40"),
                URLQueryItem(name: "sort", value: "popular"),
            ]
            let (data, status) = try await SubtitleHTTP.get(components.url!, headers: ["X-API-Key": key])
            guard (200..<300).contains(status) else {
                throw ZelefinError.server(SubtitleHTTP.message(data) ?? "SubSource answered \(status).")
            }
            found += matches(in: data, season: item.seasonIndex, episode: item.kind == .episode ? item.episodeIndex : nil)
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    static func matches(in data: Data, season: Int?, episode: Int?) -> [RemoteSubtitleMatch] {
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let rows = root["data"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let id = int(row["subtitleId"]) else { return nil }
            let releases = (row["releaseInfo"] as? [String] ?? []).filter { !$0.isEmpty }
            let names = releases + fileNames(row["files"])
            if let episode, !fits(names, season: season, episode: episode) { return nil }
            let title = releases.first ?? names.first ?? "Subtitle"
            var detail = ["SubSource"]
            if row["hearingImpaired"] as? Bool == true { detail.append("SDH") }
            if row["foreignParts"] as? Bool == true { detail.append("Forced") }
            let downloads = int(row["downloads"]) ?? 0
            if downloads > 0 { detail.append("\(downloads.formatted()) downloads") }
            return RemoteSubtitleMatch(
                id: "subsource|\(id)",
                title: title,
                detail: detail.joined(separator: " · "),
                isHashMatch: false,
                downloadCount: downloads
            )
        }
    }

    static func download(id: String) async throws -> Data {
        guard let key = SubtitleProviderStore.key(for: .subSource), Int(id) != nil,
              let url = URL(string: "https://api.subsource.net/api/v1/subtitles/\(id)/download") else {
            throw ZelefinError.server("That subtitle can't be downloaded.")
        }
        let (data, status) = try await SubtitleHTTP.get(url, headers: ["X-API-Key": key])
        guard status == 200, !data.isEmpty else {
            throw ZelefinError.server("SubSource didn't send the file. Try again.")
        }
        return data
    }

    private static func movieID(for item: MediaItem, key: String) async throws -> Int? {
        let episode = item.kind == .episode
        let title = episode ? (item.seriesName ?? "") : item.name
        if !episode, let imdb = imdbID(item.imdbID) {
            let query = ["searchType": "imdb", "imdb": imdb]
            if let found = try await searchMovie(query, key: key, title: title, season: nil, series: false) { return found }
        }
        guard !title.isEmpty else { return nil }
        var query = ["searchType": "text", "q": title, "type": episode ? "series" : "movie"]
        if episode, let season = item.seasonIndex { query["season"] = String(season) }
        if !episode, let year = item.year { query["year"] = String(year) }
        return try await searchMovie(query, key: key, title: title, season: episode ? item.seasonIndex : nil, series: episode)
    }

    private static func searchMovie(_ query: [String: String], key: String, title: String, season: Int?, series: Bool) async throws -> Int? {
        var components = URLComponents(string: "https://api.subsource.net/api/v1/movies/search")!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, status) = try await SubtitleHTTP.get(components.url!, headers: ["X-API-Key": key])
        guard (200..<300).contains(status) else {
            throw ZelefinError.server(SubtitleHTTP.message(data) ?? "SubSource answered \(status).")
        }
        let rows = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]]) ?? []
        let wanted = title.lowercased()
        let ranked = rows.compactMap { row -> (Int, Int)? in
            guard let id = int(row["movieId"]) else { return nil }
            if let season, let rowSeason = int(row["season"]), rowSeason != season { return nil }
            let name = (text(row["title"]) ?? "").lowercased()
            let alternate = (text(row["alternateTitle"]) ?? "").lowercased()
            let score = name == wanted || alternate == wanted ? 2 : (name.contains(wanted) || wanted.contains(name) ? 1 : 0)
            if series, score == 0 { return nil }
            return (id, score)
        }
        return ranked.max { $0.1 < $1.1 }?.0 ?? (series ? nil : ranked.first?.0)
    }

    /// Keeps a season listing row when it names this episode, or names no episode at all.
    static func fits(_ names: [String], season: Int?, episode: Int) -> Bool {
        let folded = names.map { $0.lowercased() }
        let markers = folded.flatMap(episodeMarkers)
        guard !markers.isEmpty else { return true }
        return markers.contains { marker in
            marker.episode == episode && (season == nil || marker.season == nil || marker.season == season)
        }
    }

    private static func episodeMarkers(_ text: String) -> [(season: Int?, episode: Int)] {
        let pattern = #/(?:s(\d{1,2})e(\d{1,3})|(\d{1,2})x(\d{1,3}))/#
        return text.matches(of: pattern).compactMap { match in
            if let season = match.1.flatMap({ Int($0) }), let episode = match.2.flatMap({ Int($0) }) {
                return (season, episode)
            }
            if let season = match.3.flatMap({ Int($0) }), let episode = match.4.flatMap({ Int($0) }) {
                return (season, episode)
            }
            return nil
        }
    }

    private static func fileNames(_ value: Any?) -> [String] {
        if let names = value as? [String] { return names }
        if let rows = value as? [[String: Any]] {
            return rows.compactMap { text($0["name"]) ?? text($0["fileName"]) }
        }
        return []
    }
}

enum SubvaultClient {
    static func search(_ item: MediaItem, language: String) async throws -> [RemoteSubtitleMatch] {
        guard item.kind == .episode,
              let series = item.seriesName, series.count >= 3,
              let season = item.seasonIndex, let episode = item.episodeIndex else { return [] }
        guard let showID = try await showID(series: series, season: season) else { return [] }
        var found: [RemoteSubtitleMatch] = []
        for name in SubtitleLanguage.subvault(language) {
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            guard let url = URL(string: "https://api.subvault.tv/subtitles/get/\(showID)/\(season)/\(episode)/\(encoded)") else { continue }
            let (data, status) = try await getRetrying(url)
            if status == 404 { continue }
            if status == 423 {
                throw ZelefinError.server("Subvault is still updating this show. Try again in a minute.")
            }
            guard (200..<300).contains(status) else {
                throw ZelefinError.server("Subvault answered \(status).")
            }
            found += matches(in: data, season: season, episode: episode)
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    static func matches(in data: Data, season: Int, episode: Int) -> [RemoteSubtitleMatch] {
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let info = root["episode"] as? [String: Any] {
            let title = (info["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let blank = ["", "n/a", "na", "unknown", "tbd", "tba", "-"]
            if blank.contains(title) { return [] }
            if let gotSeason = int(info["season"]), gotSeason != season { return [] }
            if let gotEpisode = int(info["number"]), gotEpisode != episode { return [] }
        }
        let rows = root["matchingSubtitles"] as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard row["completed"] as? Bool != false,
                  let uri = row["downloadUri"] as? String, uri.hasPrefix("/subtitles/download/") else { return nil }
            let version = text(row["version"]) ?? ""
            let release = text(row["release"]) ?? ""
            let qualities = (row["qualities"] as? [String] ?? []).joined(separator: " ")
            let title = [release, version, qualities].filter { !$0.isEmpty }.joined(separator: " ")
            var detail = ["Subvault"]
            if let source = text(row["source"]) { detail.append(source) }
            if row["hearingImpaired"] as? Bool == true { detail.append("SDH") }
            let downloads = int(row["downloadCount"]) ?? 0
            if downloads > 0 { detail.append("\(downloads.formatted()) downloads") }
            return RemoteSubtitleMatch(
                id: "subvault|\(uri)",
                title: title.isEmpty ? "Subtitle" : title,
                detail: detail.joined(separator: " · "),
                isHashMatch: false,
                downloadCount: downloads
            )
        }
    }

    static func download(path: String) async throws -> Data {
        guard path.hasPrefix("/subtitles/download/"), let url = URL(string: "https://api.subvault.tv\(path)") else {
            throw ZelefinError.server("That subtitle can't be downloaded.")
        }
        let (data, status) = try await SubtitleHTTP.get(url, headers: [:])
        guard status == 200, !data.isEmpty else {
            throw ZelefinError.server("Subvault didn't send the file. Try again.")
        }
        return data
    }

    private static func showID(series: String, season: Int) async throws -> String? {
        let encoded = series.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? series
        guard let url = URL(string: "https://api.subvault.tv/shows/search/\(encoded)") else { return nil }
        let (data, status) = try await SubtitleHTTP.get(url, headers: [:])
        if status == 404 { return nil }
        guard (200..<300).contains(status) else {
            throw ZelefinError.server("Subvault answered \(status).")
        }
        let shows = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["shows"] as? [[String: Any]]) ?? []
        return pickShow(shows, series: series, season: season)
    }

    static func pickShow(_ shows: [[String: Any]], series: String, season: Int) -> String? {
        let wanted = series.lowercased()
        let candidates = shows.compactMap { show -> (String, Int)? in
            guard let id = show["id"] as? String else { return nil }
            let name = (show["name"] as? String ?? "").lowercased()
            let seasons = (show["seasons"] as? [Any] ?? []).compactMap(int)
            if !seasons.isEmpty, !seasons.contains(season) { return nil }
            let score = name == wanted ? 3 : (name.hasPrefix(wanted) || wanted.hasPrefix(name) ? 1 : 0)
            guard score > 0 else { return nil }
            return (id, score)
        }
        return candidates.max { $0.1 < $1.1 }?.0
    }

    private static func getRetrying(_ url: URL) async throws -> (Data, Int) {
        var last = try await SubtitleHTTP.get(url, headers: [:])
        for _ in 0..<2 where last.1 == 423 {
            try await Task.sleep(for: .seconds(2))
            last = try await SubtitleHTTP.get(url, headers: [:])
        }
        return last
    }
}

enum SubtitleHTTP {
    static func get(_ url: URL, headers: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func message(_ data: Data) -> String? {
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let text = (root["message"] as? String) ?? (root["error"] as? String) ?? ""
        return text.isEmpty ? nil : text
    }

    private static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        return "Zelefin v\(version)"
    }
}

private func imdbID(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let digits = raw.filter(\.isNumber)
    return digits.isEmpty ? nil : "tt\(digits)"
}

private func text(_ value: Any?) -> String? {
    guard let value = value as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || trimmed == "null" ? nil : trimmed
}

private func int(_ value: Any?) -> Int? {
    if let value = value as? Int { return value }
    if let value = value as? NSNumber { return value.intValue }
    if let value = value as? String { return Int(value) }
    return nil
}

import Foundation

/// The person's own OpenSubtitles.com account, used from this device. Separate from the server plugin.
struct OpenSubtitlesAPI: Sendable {
    private let secrets = SecretStore()

    private enum Account {
        static let user = "opensubtitles.user"
        static let password = "opensubtitles.password"
        static let token = "opensubtitles.token"
        static let host = "opensubtitles.host"
        static let key = "opensubtitles.key"
    }

    /// The key the app was built with, from the untracked `Secrets.xcconfig`.
    static var bundledKey: String? {
        let key = (Bundle.main.object(forInfoDictionaryKey: "OpenSubtitlesAPIKey") as? String)?
            .trimmingCharacters(in: .whitespaces)
        return key?.isEmpty == false ? key : nil
    }

    var apiKey: String? { Self.bundledKey ?? secrets.load(account: Account.key) }
    var userName: String? { secrets.load(account: Account.user) }
    var isSignedIn: Bool { secrets.load(account: Account.token) != nil }

    /// Returns how many downloads a day the account allows.
    @discardableResult
    func signIn(user: String, password: String, apiKey: String? = nil) async throws -> Int? {
        if let apiKey, !apiKey.isEmpty { secrets.save(apiKey, account: Account.key) }
        struct Response: Decodable {
            struct User: Decodable { var allowed_downloads: Int? }
            var token: String
            var base_url: String?
            var user: User?
        }
        secrets.delete(account: Account.token)
        secrets.delete(account: Account.host)
        let data = try await send("login", body: ["username": user, "password": password])
        let response = try JSONDecoder().decode(Response.self, from: data)
        secrets.save(user, account: Account.user)
        secrets.save(password, account: Account.password)
        secrets.save(response.token, account: Account.token)
        if let host = response.base_url, host.hasSuffix("opensubtitles.com") {
            secrets.save(host, account: Account.host)
        }
        return response.user?.allowed_downloads
    }

    func signOut() async {
        if isSignedIn { _ = try? await send("logout", method: "DELETE") }
        for account in [Account.user, Account.password, Account.token, Account.host] {
            secrets.delete(account: account)
        }
    }

    func search(_ item: MediaItem, language: String, movieHash: String? = nil, fileName: String? = nil) async throws -> [RemoteSubtitleMatch] {
        var query = ["languages": Self.languages(language)]
        if item.kind == .episode, let series = item.seriesName, let season = item.seasonIndex, let episode = item.episodeIndex {
            query["query"] = series
            query["season_number"] = String(season)
            query["episode_number"] = String(episode)
        } else if let imdb = item.imdbID.flatMap({ Int($0.filter(\.isNumber)) }) {
            query["imdb_id"] = String(imdb)
        } else if let tmdb = item.tmdbID {
            query["tmdb_id"] = String(tmdb)
        } else {
            query["query"] = item.name
        }
        // Hash matches come back marked, and OpenSubtitles keeps them ahead of the other results.
        if let movieHash, movieHash.count == 16 {
            query["moviehash"] = movieHash
        }
        let found = try Self.matches(in: try await send("subtitles", method: "GET", query: query))
        return OpenSubtitlesMatch.ranked(found, fileName: fileName)
    }

    static func matches(in data: Data) throws -> [RemoteSubtitleMatch] {
        struct Response: Decodable {
            struct Result: Decodable {
                struct Attributes: Decodable {
                    struct File: Decodable {
                        var file_id: Int
                        var file_name: String?
                    }

                    var release: String?
                    var download_count: Int?
                    var moviehash_match: Bool?
                    var hearing_impaired: Bool?
                    var foreign_parts_only: Bool?
                    var ai_translated: Bool?
                    var machine_translated: Bool?
                    var files: [File]?
                }

                var attributes: Attributes
            }

            var data: [Result]
        }
        return try JSONDecoder().decode(Response.self, from: data).data.compactMap { result in
            let info = result.attributes
            guard let file = info.files?.first else { return nil }
            var detail: [String] = []
            if info.hearing_impaired == true { detail.append("SDH") }
            if info.foreign_parts_only == true { detail.append("Forced") }
            if info.ai_translated == true || info.machine_translated == true { detail.append("Translated") }
            if info.moviehash_match == true { detail.append("Hash match") }
            if let count = info.download_count, count > 0 { detail.append("\(count.formatted()) downloads") }
            let title = [info.release, file.file_name].compactMap { $0 }.first { !$0.isEmpty } ?? "Subtitle"
            return RemoteSubtitleMatch(
                id: String(file.file_id),
                title: title,
                detail: detail.joined(separator: " · "),
                isHashMatch: info.moviehash_match == true,
                downloadCount: info.download_count ?? 0
            )
        }
    }

    /// The subtitle file itself, as SRT. Counts against the account's daily downloads.
    func download(fileID: String) async throws -> Data {
        struct Response: Decodable { var link: URL }
        guard let id = Int(fileID) else { throw ZelefinError.server("That subtitle can't be downloaded.") }
        let data = try await send("download", body: ["file_id": id, "sub_format": "srt"])
        let link = try JSONDecoder().decode(Response.self, from: data).link
        let (file, response) = try await URLSession.shared.data(from: link)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ZelefinError.server("OpenSubtitles didn't send the file. Try again.")
        }
        return file
    }

    /// OpenSubtitles splits some languages by region and uses its own code for Norwegian.
    private static func languages(_ code: String) -> String {
        switch code {
        case "pt": "pt-br,pt-pt"
        case "zh": "zh-cn,zh-tw"
        case "nb": "no"
        default: code
        }
    }

    private func send(
        _ path: String,
        method: String = "POST",
        query: [String: String] = [:],
        body: [String: Any]? = nil,
        mayRetry: Bool = true
    ) async throws -> Data {
        guard let apiKey else {
            throw ZelefinError.server("This build has no OpenSubtitles API key. Add one in Settings → OpenSubtitles.")
        }
        let host = secrets.load(account: Account.host) ?? "api.opensubtitles.com"
        var components = URLComponents(string: "https://\(host)/api/v1/\(path)")!
        // The API redirects unless parameters are lowercase and in alphabetical order.
        if !query.isEmpty {
            components.queryItems = query.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value.lowercased()) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        request.setValue("Zelefin v\(version)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = secrets.load(account: Account.token) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200 ..< 300).contains(status) { return data }
        // Sign-ins last a day; get a new one with the saved password, once.
        if status == 401, mayRetry, path != "login", path != "logout",
           let user = userName, let password = secrets.load(account: Account.password) {
            try await signIn(user: user, password: password)
            return try await send(path, method: method, query: query, body: body, mayRetry: false)
        }
        let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
        if status == 403, message == "You cannot consume this service" {
            throw ZelefinError.server("OpenSubtitles didn't accept the API key. Check that you copied the key from your API consumer page, not your password.")
        }
        throw ZelefinError.server(message ?? "OpenSubtitles answered \(status).")
    }
}

/// Picks the subtitle that belongs to the file being watched, and keeps the rest in a stable order.
enum OpenSubtitlesMatch {
    static let chunkSize = 65_536

    /// OpenSubtitles movie hash: file size plus the first and last 64 KiB, as little-endian 64-bit words.
    static func movieHash(size: UInt64, head: Data, tail: Data) -> String? {
        guard size >= UInt64(chunkSize * 2), head.count == chunkSize, tail.count == chunkSize else { return nil }
        var hash = size
        for chunk in [head, tail] {
            for offset in stride(from: 0, to: chunkSize, by: 8) {
                var word: UInt64 = 0
                for byte in 0..<8 {
                    word |= UInt64(chunk[offset + byte]) << (8 * byte)
                }
                hash &+= word
            }
        }
        return String(format: "%016llx", hash)
    }

    /// Hash of the original file. Nil when the server will not return byte ranges, so a search still runs.
    static func hashOfRemoteFile(url: URL, headers: [String: String]) async -> String? {
        async let head = range(url: url, headers: headers, value: "bytes=0-\(chunkSize - 1)")
        async let tail = range(url: url, headers: headers, value: "bytes=-\(chunkSize)")
        guard let head = await head, let tail = await tail, let size = head.total ?? tail.total else { return nil }
        return movieHash(size: size, head: head.data, tail: tail.data)
    }

    /// Hash matches first, then releases whose name fits this file, then the most downloaded.
    static func ranked(_ matches: [RemoteSubtitleMatch], fileName: String?) -> [RemoteSubtitleMatch] {
        matches.map { match in
            let likely = !match.isHashMatch && isLikelyMatch(fileName: fileName, release: match.title)
            guard likely, !match.detail.contains("Likely match") else { return match }
            let detail = match.detail.isEmpty ? "Likely match" : "Likely match · \(match.detail)"
            return RemoteSubtitleMatch(
                id: match.id,
                title: match.title,
                detail: detail,
                isHashMatch: match.isHashMatch,
                downloadCount: match.downloadCount
            )
        }
        .sorted { left, right in
            if left.isHashMatch != right.isHashMatch { return left.isHashMatch }
            let leftScore = releaseScore(fileName: fileName, release: left.title)
            let rightScore = releaseScore(fileName: fileName, release: right.title)
            if leftScore != rightScore { return leftScore > rightScore }
            if left.downloadCount != right.downloadCount { return left.downloadCount > right.downloadCount }
            return left.title.localizedStandardCompare(right.title) == .orderedAscending
        }
    }

    /// Shared release words, with a penalty when the file and the subtitle name different sources.
    static func releaseScore(fileName: String?, release: String) -> Int {
        guard let fileName, !fileName.isEmpty else { return 0 }
        let file = tags(fileName)
        let subtitle = tags(release)
        var score = file.intersection(subtitle).count * 4
        let sources: Set<String> = ["webdl", "webrip", "hdtv", "bluray", "dvdrip", "remux"]
        let fileSource = file.intersection(sources)
        let subtitleSource = subtitle.intersection(sources)
        if !fileSource.isEmpty, !subtitleSource.isEmpty, fileSource.isDisjoint(with: subtitleSource) {
            score -= 6
        }
        return score
    }

    /// A likely match shares release words with this file and names the same source, such as WEB or BluRay.
    static func isLikelyMatch(fileName: String?, release: String) -> Bool {
        guard releaseScore(fileName: fileName, release: release) > 0, let fileName else { return false }
        let sources: Set<String> = ["webdl", "webrip", "hdtv", "bluray", "dvdrip", "remux"]
        let fileSource = tags(fileName).intersection(sources)
        let subtitleSource = tags(release).intersection(sources)
        if !fileSource.isEmpty, !subtitleSource.isEmpty, fileSource.isDisjoint(with: subtitleSource) {
            return false
        }
        return true
    }

    static func fileName(path: String?, name: String?) -> String? {
        if let path, !path.isEmpty {
            let last = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init)
            if let last, !last.isEmpty { return last }
        }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func tags(_ text: String) -> Set<String> {
        let folded = text.lowercased()
            .replacingOccurrences(of: "web-dl", with: "webdl")
            .replacingOccurrences(of: "web.dl", with: "webdl")
            .replacingOccurrences(of: "blu-ray", with: "bluray")
            .replacingOccurrences(of: "blu.ray", with: "bluray")
        var words = Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if words.contains("bdrip") || words.contains("brrip") { words.insert("bluray") }
        if words.contains("webrip") { words.insert("webrip") }
        return words
    }

    private static func range(url: URL, headers: [String: String], value: String) async -> (data: Data, total: UInt64?)? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(value, forHTTPHeaderField: "Range")
        for (name, header) in headers {
            request.setValue(header, forHTTPHeaderField: name)
        }
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request) else { return nil }
        guard let http = response as? HTTPURLResponse, http.statusCode == 206 else {
            // A server that ignores Range would otherwise send the whole movie.
            bytes.task.cancel()
            return nil
        }
        if let length = http.value(forHTTPHeaderField: "Content-Length").flatMap(Int.init), length != chunkSize {
            bytes.task.cancel()
            return nil
        }
        var data = Data()
        data.reserveCapacity(chunkSize)
        do {
            for try await byte in bytes {
                if data.count == chunkSize {
                    bytes.task.cancel()
                    return nil
                }
                data.append(byte)
            }
        } catch {
            bytes.task.cancel()
            return nil
        }
        bytes.task.cancel()
        guard data.count == chunkSize else { return nil }
        return (data, totalSize(http.value(forHTTPHeaderField: "Content-Range")))
    }

    private static func totalSize(_ contentRange: String?) -> UInt64? {
        guard let contentRange, let slash = contentRange.lastIndex(of: "/") else { return nil }
        return UInt64(contentRange[contentRange.index(after: slash)...])
    }
}

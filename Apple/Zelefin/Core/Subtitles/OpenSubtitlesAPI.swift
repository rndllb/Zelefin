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

    func search(_ item: MediaItem, language: String) async throws -> [RemoteSubtitleMatch] {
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
        return try Self.matches(in: try await send("subtitles", method: "GET", query: query))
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
            if let count = info.download_count, count > 0 { detail.append("\(count.formatted()) downloads") }
            let title = [info.release, file.file_name].compactMap { $0 }.first { !$0.isEmpty } ?? "Subtitle"
            return RemoteSubtitleMatch(id: String(file.file_id), title: title, detail: detail.joined(separator: " · "), isHashMatch: false)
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

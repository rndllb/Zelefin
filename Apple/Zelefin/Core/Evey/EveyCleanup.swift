import Foundation

// What the Librarian plugin shows, read and changed through Evey's own routes. Every change here
// is one Evey itself guards: trash can be restored, and only "delete" is for good.

struct EveyGaps: Decodable, Sendable {
    struct Episode: Decodable, Hashable, Sendable {
        var episode: Int?
        var title: String?
    }

    struct Season: Decodable, Hashable, Sendable {
        var season: Int?
        var whole: Bool?
        var episodes: [Episode]?
    }

    struct Series: Decodable, Hashable, Sendable {
        var seriesId: String
        var title: String?
        var seasons: [Season]?

        var summary: String {
            (seasons ?? []).map { season in
                let number = season.season ?? 0
                if season.whole == true { return "Season \(number)" }
                let episodes = (season.episodes ?? []).compactMap(\.episode).map(String.init).joined(separator: ", ")
                return "S\(number): \(episodes)"
            }.joined(separator: " · ")
        }
    }

    struct Film: Decodable, Hashable, Sendable {
        var title: String?
        var releaseDate: String?
        var tmdbId: EveyInt?
        var requestStatus: String?
    }

    struct Saga: Decodable, Hashable, Sendable {
        var collectionId: String
        var name: String?
        var missing: [Film]?
    }

    var series: [Series]?
    var sagas: [Saga]?
}

struct EveyDuplicateGroup: Identifiable, Sendable {
    var id: String { entries.map(\.id).joined(separator: "|") }
    var title: String
    var entries: [EveyPublicItem]

    var isSeries: Bool { entries.first?.isSeries == true }

    /// Names the group by its copies, as the plugin does: a new copy brings it back.
    var dismissalKey: String { "dup:" + entries.map(\.id).sorted().joined(separator: ",") }

    /// Films: the copy to keep (the chosen one, else the best) and the spare files.
    func plan(keeping chosen: String?) -> (keep: EveyPublicItem, spares: [EveyPublicItem])? {
        let files = entries.filter { $0.filePath?.isEmpty == false }
        guard !isSeries, files.count > 1 else { return nil }
        guard let keep = files.first(where: { $0.id == chosen }) ?? files.max(by: { Self.score($0).lexicographicallyPrecedes(Self.score($1)) }) else { return nil }
        return (keep, files.filter { $0.id != keep.id })
    }

    private static func score(_ item: EveyPublicItem) -> [Int64] {
        let quality = item.quality
        return [
            quality?.height?.value ?? 0,
            quality?.hdrType?.isEmpty == false ? 1 : 0,
            quality?.bitDepth?.value ?? 0,
            quality?.bitrate?.value ?? 0,
            item.fileSize?.value ?? 0
        ]
    }
}

/// The Librarian plugin's rules for telling copies apart from films that only share a name.
enum EveyDuplicates {
    static func find(_ items: [EveyPublicItem]) -> [EveyDuplicateGroup] {
        var byKey: [String: [EveyPublicItem]] = [:]
        var order: [String] = []
        for item in items {
            guard let title = item.title, !title.isEmpty else { continue }
            let key = "\(item.type ?? ""):\(normal(title)):\(item.year ?? 0)"
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(item)
        }
        return order.flatMap { key -> [EveyDuplicateGroup] in
            var clusters: [[EveyPublicItem]] = []
            for item in byKey[key] ?? [] {
                if let index = clusters.firstIndex(where: { $0.contains { sameWork(item, $0) } }) {
                    clusters[index].append(item)
                } else {
                    clusters.append([item])
                }
            }
            return clusters.filter { $0.count > 1 }.map { EveyDuplicateGroup(title: $0[0].title ?? "", entries: $0) }
        }
    }

    private static func normal(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "^(le|la|les|l|the|a|an|un|une|der|die|das) ", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static let noise = Set(("2160p 1080p 1080i 720p 576p 480p 4k uhd hd sd fhd bluray bdrip brrip bdremux remux web webrip webdl dl hdtv "
        + "dvdrip dvd dvdscr hdrip x264 x265 h264 h265 hevc avc xvid divx mpeg4 aac ac3 eac3 dts dtshd truehd atmos mp3 "
        + "flac hdr hdr10 dv dolby vision 10bit 8bit multi vff vfq vf vo vostfr truefrench french english subfrench "
        + "proper repack internal limited mkv avi mp4 m4v ts").split(separator: " ").map(String.init))

    private static let editions = [
        "3d": "3d", "imax": "imax", "extended": "extended", "unrated": "unrated", "uncut": "uncut",
        "remastered": "remastered", "theatrical": "theatrical", "directors": "directors", "director": "directors"
    ]

    private static func words(_ path: String) -> (words: Set<String>, edition: String) {
        let name = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let base = name.replacingOccurrences(of: "\\.[A-Za-z0-9]{2,4}$", with: "", options: .regularExpression)
        var words = Set<String>()
        var found: [String] = []
        for word in normal(base).split(separator: " ").map(String.init) {
            if noise.contains(word) || word.range(of: "^(19|20)\\d\\d$", options: .regularExpression) != nil { continue }
            if let edition = editions[word] { found.append(edition) } else { words.insert(word) }
        }
        return (words, found.sorted().joined(separator: "+"))
    }

    private static func sameWork(_ a: EveyPublicItem, _ b: EveyPublicItem) -> Bool {
        if let first = a.filePath, !first.isEmpty, let second = b.filePath, !second.isEmpty {
            let one = words(first), two = words(second)
            if one.edition != two.edition { return false }
            if !one.words.isSubset(of: two.words), !two.words.isSubset(of: one.words) { return false }
        }
        let first = Double(a.quality?.durationMs?.value ?? 0)
        let second = Double(b.quality?.durationMs?.value ?? 0)
        if first > 0, second > 0, abs(first - second) / max(first, second) > 0.08 { return false }
        return true
    }
}

struct EveyTrashedFile: Decodable, Hashable, Sendable, Identifiable {
    var trashedPath: String
    var originalPath: String?
    var title: String?
    var seriesTitle: String?
    var season: Int?
    var episode: Int?
    var size: EveyInt?
    var reason: String?
    var trashedBy: String?

    var id: String { trashedPath }

    var why: String? {
        let cause: String? = switch reason {
        case "duplicate": "Duplicate"
        case "duplicate_episode": "Duplicate episode"
        case "manual": "Removed by hand"
        default: nil
        }
        let by = trashedBy.flatMap { $0.isEmpty ? nil : "by \($0)" }
        let text = [cause, by].compactMap(\.self).joined(separator: " ")
        return text.isEmpty ? nil : text
    }

    var name: String {
        if let seriesTitle, !seriesTitle.isEmpty { return "\(seriesTitle) S\(season ?? 0)E\(episode ?? 0)" }
        if let title, !title.isEmpty { return title }
        return originalPath?.split(separator: "/").last.map(String.init) ?? trashedPath
    }
}

/// What a series merge would move, as Evey works it out before anything happens.
struct EveyMergePreview: Decodable, Sendable {
    struct Move: Decodable, Sendable { var state: String? }
    var state: String?
    var moves: [Move]?

    var movable: Int { (moves ?? []).filter { $0.state == "ok" }.count }
}

extension EveyLibraryClient {
    private struct Failure: Decodable { var message: String? }
    private struct Outcome: Decodable { var failed: [Failure]? }

    func catalogGaps(pluginID: String) async throws -> EveyGaps {
        let token = try await pluginToken(pluginID)
        let data = try await api.pluginData("GET", "/api/v1/public/catalog-gaps", token: token)
        return try JSONDecoder().decode(EveyGaps.self, from: data)
    }

    /// The plugin keeps what was set aside as a list in its own preferences.
    func dismissedFindings(pluginID: String) async throws -> Set<String> {
        struct Pref: Decodable { var value: String? }
        let token = try await pluginToken(pluginID)
        // No preference yet answers with an error: nothing has been set aside.
        guard let data = try? await api.pluginData("GET", "/api/v1/plugin-prefs/dismissed", token: token) else { return [] }
        let text = (try JSONDecoder().decode(Pref.self, from: data)).value ?? "[]"
        return Set((try? JSONDecoder().decode([String].self, from: Data(text.utf8))) ?? [])
    }

    func saveDismissed(_ keys: Set<String>, pluginID: String) async throws {
        let token = try await pluginToken(pluginID)
        let text = String(decoding: try JSONEncoder().encode(keys.sorted()), as: UTF8.self)
        _ = try await api.pluginData("PUT", "/api/v1/plugin-prefs/dismissed", token: token, body: api.json(["value": text]))
    }

    func requestMissingFilms(_ tmdbIDs: [Int64]) async throws {
        let items: [[String: Any]] = tmdbIDs.map { ["mediaType": "movie", "tmdbId": $0] }
        try check(await api.data("POST", "/api/v1/admin/media-requests/missing", body: api.json(["items": items])))
    }

    func duplicates(pluginID: String) async throws -> [EveyDuplicateGroup] {
        let token = try await pluginToken(pluginID)
        return EveyDuplicates.find(try await publicItems(token: token))
    }

    /// Moves spare copies to the library trash, noting which copy was kept.
    func trashCopies(_ spares: [String], keeping kept: String) async throws {
        let body = try api.json([
            "ids": spares,
            "reason": "duplicate",
            "kept": spares.map { ["id": $0, "keptId": kept] }
        ])
        try check(await api.data("POST", "/api/v1/admin/media/trash", body: body))
    }

    func previewMerge(from source: String, into target: String) async throws -> EveyMergePreview {
        try await api.decode(
            EveyMergePreview.self, "/api/v1/admin/media/series/merge/preview",
            method: "POST", body: api.json(["sourceId": source, "targetId": target])
        )
    }

    func merge(from source: String, into target: String) async throws {
        try check(await api.data("POST", "/api/v1/admin/media/series/merge", body: api.json(["sourceId": source, "targetId": target])))
    }

    func trashedFiles() async throws -> [EveyTrashedFile] {
        struct List: Decodable { var items: [EveyTrashedFile]? }
        return try await api.decode(List.self, "/api/v1/admin/media/trash").items ?? []
    }

    func restoreTrashed(_ paths: [String]) async throws {
        try check(await api.data("POST", "/api/v1/admin/media/trash/restore-batch", body: api.json(["trashedPaths": paths])))
    }

    /// Deletes for good.
    func purgeTrashed(_ paths: [String]) async throws {
        try check(await api.data("POST", "/api/v1/admin/media/trash/purge", body: api.json(["trashedPaths": paths])))
    }

    /// Evey answers OK even when some files failed; say so.
    private func check(_ data: Data) throws {
        let failed = (try? JSONDecoder().decode(Outcome.self, from: data))?.failed ?? []
        guard !failed.isEmpty else { return }
        throw ZelefinError.server("\(failed.count) couldn't be done. \(failed.first?.message ?? "")")
    }
}

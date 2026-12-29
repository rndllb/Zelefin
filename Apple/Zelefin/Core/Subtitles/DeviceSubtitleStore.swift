import Foundation

/// Subtitles kept on this device only. Nothing is written to the media server, so any user can add them
/// on any server, and they follow a title across servers by its database IDs.
enum DeviceSubtitleStore {
    struct Entry: Codable, Identifiable, Hashable, Sendable {
        let id: String
        let file: String
        let language: String
        let name: String
        let title: String
        let keys: [String]
    }

    /// Stream indices from here up mean a device file, which the server must never be told about.
    static let firstStreamIndex = 100_000

    static let formats = ["srt", "vtt", "ass", "ssa"]

    static func isDevice(_ sidecar: ExternalSubtitleSidecar) -> Bool { sidecar.streamIndex >= firstStreamIndex }

    /// Every way the same title can be recognised. Episodes carry their number too, in case a server
    /// reports the show's ID on each episode.
    static func keys(for item: MediaItem) -> [String] {
        let isEpisode = item.kind == .episode
        let number = isEpisode ? "|s\(item.seasonIndex ?? -1)e\(item.episodeIndex ?? -1)" : ""
        var keys: [String] = []
        if let tmdb = item.tmdbID { keys.append("tmdb:\(item.kind == .episode ? "tv" : "movie"):\(tmdb)\(number)") }
        if let imdb = item.imdbID, !imdb.isEmpty { keys.append("imdb:\(imdb.lowercased())\(number)") }
        if isEpisode {
            if let series = item.seriesName, item.seasonIndex != nil, item.episodeIndex != nil {
                keys.append("show:\(series.lowercased())\(number)")
            }
        } else {
            // Home rows often carry only the year, a title's own page the full date and database IDs.
            let year = item.year ?? item.premiereDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) }
            keys.append("name:\(item.name.lowercased())|\(year ?? 0)")
        }
        // Lists don't always carry the same details as a title's own page.
        keys.append("item:\(item.id)")
        return keys
    }

    /// Newest first.
    static func all() -> [Entry] {
        guard let data = try? Data(contentsOf: index), let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return entries.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
    }

    static func entries(for item: MediaItem) -> [Entry] {
        let wanted = Set(keys(for: item))
        return all().filter { !wanted.isDisjoint(with: $0.keys) }
    }

    static func sidecars(for item: MediaItem) -> [ExternalSubtitleSidecar] {
        entries(for: item).map(sidecar)
    }

    static func sidecar(_ entry: Entry) -> ExternalSubtitleSidecar {
        ExternalSubtitleSidecar(
            url: playableURL(for: entry),
            name: "On Device: \(entry.name)",
            language: entry.language,
            formatHint: (entry.file as NSString).pathExtension,
            isForced: false,
            isHearingImpaired: false,
            // From the file's ID, so a choice still means the same file after others come and go.
            streamIndex: firstStreamIndex + (Int(entry.id.prefix(7), radix: 16) ?? 0)
        )
    }

    /// Where the last line ends, when that is so far short of the video that the file was probably made
    /// for something else, such as an extra or a short. Nil when it looks right or can't be told.
    static func earlyEnd(of data: Data, runtime: TimeInterval?) -> TimeInterval? {
        guard let runtime, runtime > 0 else { return nil }
        // SRT and VTT put the end after the arrow; ASS puts it third on a Dialogue line.
        let pattern = #/(?:-->[ \t]*|Dialogue:[^,\n]*,[^,\n]*,)(?:(\d+):)?(\d{1,2}):(\d{2})[,.]\d+/#
        var last: TimeInterval = 0
        for match in String(decoding: data, as: UTF8.self).matches(of: pattern) {
            let hours = match.1.flatMap { Double($0) } ?? 0
            last = max(last, hours * 3600 + (Double(match.2) ?? 0) * 60 + (Double(match.3) ?? 0))
        }
        // Long credits leave the end silent, so only a large gap counts.
        return last > 0 && last < runtime * 0.6 ? last : nil
    }

    @discardableResult
    static func add(_ data: Data, format: String, name: String, language: String, item: MediaItem) throws -> Entry {
        let format = format.lowercased()
        guard formats.contains(format), !data.isEmpty, data.count < 5_000_000 else {
            throw ZelefinError.server("That isn't a subtitle file Zelefin can play. Use SRT, VTT or ASS.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let label = item.kind == .episode
            ? [item.seriesName, "S\(item.seasonIndex ?? 0)E\(item.episodeIndex ?? 0)"].compactMap { $0 }.joined(separator: " ")
            : item.name
        let entry = Entry(id: id, file: "\(id).\(format)", language: language, name: name, title: label, keys: keys(for: item))
        try data.write(to: url(for: entry), options: .atomic)
        try save([entry] + all())
        return entry
    }

    static func remove(_ entry: Entry) {
        for file in [url(for: entry), playableCopy(for: entry), timingURL(for: entry)] {
            try? FileManager.default.removeItem(at: file)
        }
        try? save(all().filter { $0.id != entry.id })
    }

    static func url(for entry: Entry) -> URL { folder.appending(path: entry.file) }

    // MARK: Timing

    /// The timing measured for this subtitle against one version of the title, if it has been.
    static func timing(of entry: Entry, version: String) -> SubtitleTiming.Correction? {
        timings(entry)[version]
    }

    static func saveTiming(_ correction: SubtitleTiming.Correction, of entry: Entry, version: String) {
        // It may have been removed while it was being measured.
        guard FileManager.default.fileExists(atPath: url(for: entry).path) else { return }
        var all = timings(entry)
        all[version] = correction
        try? JSONEncoder().encode(all).write(to: timingURL(for: entry), options: .atomic)
    }

    /// Sets the copy the player reads to the timing known for this version, or to the saved times.
    static func stageTiming(for item: MediaItem, version: String) {
        for entry in entries(for: item) { stageTiming(entry, version: version) }
    }

    /// True when the copy the player reads changed.
    @discardableResult
    static func stageTiming(_ entry: Entry, version: String) -> Bool {
        guard let original = try? Data(contentsOf: url(for: entry)) else { return false }
        let wanted = SubtitleTiming.rewrite(original, correction: timing(of: entry, version: version) ?? .identity)
        let copy = playableCopy(for: entry)
        let changes = (try? Data(contentsOf: copy)) ?? original != wanted
        // Always at the same path, so the player can read it again in place.
        if changes || !FileManager.default.fileExists(atPath: copy.path) {
            do { try wanted.write(to: copy, options: .atomic) } catch { return false }
        }
        return changes
    }

    private static func timings(_ entry: Entry) -> [String: SubtitleTiming.Correction] {
        guard let data = try? Data(contentsOf: timingURL(for: entry)) else { return [:] }
        return (try? JSONDecoder().decode([String: SubtitleTiming.Correction].self, from: data)) ?? [:]
    }

    private static func timingURL(for entry: Entry) -> URL { folder.appending(path: "\(entry.id).timing.json") }

    private static func playableCopy(for entry: Entry) -> URL {
        folder.appending(path: "\(entry.id).play.\((entry.file as NSString).pathExtension)")
    }

    /// The saved file is never changed; the player reads a copy carrying any timing fix.
    private static func playableURL(for entry: Entry) -> URL {
        let copy = playableCopy(for: entry)
        if !FileManager.default.fileExists(atPath: copy.path) {
            try? FileManager.default.copyItem(at: url(for: entry), to: copy)
        }
        return FileManager.default.fileExists(atPath: copy.path) ? copy : url(for: entry)
    }

    private static var index: URL { folder.appending(path: "index.json") }

    private static var folder: URL {
        // Apple TV gives apps no permanent file storage, so a subtitle there may need downloading again.
        #if os(tvOS)
        URL.cachesDirectory.appending(path: "DeviceSubtitles")
        #else
        URL.applicationSupportDirectory.appending(path: "DeviceSubtitles")
        #endif
    }

    private static func save(_ entries: [Entry]) throws {
        try JSONEncoder().encode(entries).write(to: index, options: .atomic)
    }
}

extension Notification.Name {
    /// Carries the `itemID` and the new `sidecar`, so a player already on the title can show it.
    static let zelefinDeviceSubtitleAdded = Notification.Name("zelefin.deviceSubtitleAdded")
}

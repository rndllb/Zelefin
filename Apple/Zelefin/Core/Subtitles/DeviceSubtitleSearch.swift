import Foundation

/// On-device subtitle search across every source the person turned on.
enum DeviceSubtitleSearch {
    struct Outcome: Sendable {
        var matches: [RemoteSubtitleMatch]
        /// OpenSubtitles was asked and the file hash was available.
        var checkedFile: Bool
        var note: String?
    }

    static func search(
        _ item: MediaItem,
        language: String,
        movieHash: String?,
        fileName: String?,
        providers: [SubtitleProvider]
    ) async -> Outcome {
        let chosen = providers.filter(SubtitleProviderStore.isReady)
        guard !chosen.isEmpty else {
            return Outcome(matches: [], checkedFile: false, note: nil)
        }
        var collected: [RemoteSubtitleMatch] = []
        var failures: [String] = []
        var checkedFile = false
        await withTaskGroup(of: (SubtitleProvider, Result<[RemoteSubtitleMatch], Error>).self) { group in
            for provider in chosen {
                group.addTask {
                    do {
                        return (provider, .success(try await results(provider, item: item, language: language, movieHash: movieHash, fileName: fileName)))
                    } catch {
                        return (provider, .failure(error))
                    }
                }
            }
            for await (provider, result) in group {
                switch result {
                case .success(let matches):
                    collected += matches
                    if provider == .openSubtitles, movieHash != nil { checkedFile = true }
                case .failure(let error):
                    failures.append("\(provider.title): \(error.localizedDescription)")
                }
            }
        }
        let ranked = Array(OpenSubtitlesMatch.ranked(collected, fileName: fileName).prefix(40))
        let note: String?
        if ranked.isEmpty, failures.count == chosen.count {
            note = failures.joined(separator: " ")
        } else if !failures.isEmpty {
            note = failures.joined(separator: " ")
        } else {
            note = nil
        }
        return Outcome(matches: ranked, checkedFile: checkedFile, note: note)
    }

    static func download(_ match: RemoteSubtitleMatch, season: Int?, episode: Int?) async throws -> SubtitleFile {
        let parts = match.id.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2 else {
            let data = try await OpenSubtitlesAPI().download(fileID: match.id)
            return SubtitleFile(data: data, format: "srt")
        }
        let data: Data
        switch parts[0] {
        case "opensubtitles":
            data = try await OpenSubtitlesAPI().download(fileID: parts[1])
            return SubtitleFile(data: data, format: "srt")
        case "subdl":
            data = try await SubDLClient.download(path: parts[1])
        case "subsource":
            data = try await SubSourceClient.download(id: parts[1])
        case "subvault":
            data = try await SubvaultClient.download(path: parts[1])
        default:
            throw ZelefinError.server("That subtitle can't be downloaded.")
        }
        return try SubtitleArchive.subtitle(in: data, season: season, episode: episode)
    }

    private static func results(
        _ provider: SubtitleProvider,
        item: MediaItem,
        language: String,
        movieHash: String?,
        fileName: String?
    ) async throws -> [RemoteSubtitleMatch] {
        switch provider {
        case .openSubtitles:
            return try await OpenSubtitlesAPI().search(item, language: language, movieHash: movieHash, fileName: fileName).map { match in
                var detail = match.detail
                if !detail.contains("OpenSubtitles") {
                    detail = detail.isEmpty ? "OpenSubtitles" : "OpenSubtitles · \(detail)"
                }
                return RemoteSubtitleMatch(
                    id: "opensubtitles|\(match.id)",
                    title: match.title,
                    detail: detail,
                    isHashMatch: match.isHashMatch,
                    downloadCount: match.downloadCount
                )
            }
        case .subDL:
            return try await SubDLClient.search(item, language: language, fileName: fileName)
        case .subSource:
            return try await SubSourceClient.search(item, language: language)
        case .subvault:
            return try await SubvaultClient.search(item, language: language)
        }
    }
}

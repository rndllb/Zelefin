import Foundation

/// Turns Evey's items into the app's own models.
enum EveyMapper {
    /// A stand-in tag: Evey serves artwork by item id, but the views treat a missing tag as "no picture".
    static let artTag = "evey"

    static func kind(_ type: String?) -> MediaKind? {
        switch type {
        case "MEDIA_ITEM_TYPE_MOVIE": .movie
        case "MEDIA_ITEM_TYPE_SERIES": .series
        case "MEDIA_ITEM_TYPE_SEASON": .season
        case "MEDIA_ITEM_TYPE_EPISODE": .episode
        default: nil
        }
    }

    static func seconds(_ value: EveyInt?) -> TimeInterval? {
        guard let value, value.value > 0 else { return nil }
        return TimeInterval(value.value) / 1000
    }

    static func date(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        return ISO8601DateFormatter().date(from: text)
    }

    static func libraryKind(_ type: String?) -> LibraryKind {
        switch type {
        case "LIBRARY_TYPE_MOVIES": .movies
        case "LIBRARY_TYPE_SHOWS": .shows
        case "LIBRARY_TYPE_MUSIC": .music
        case "LIBRARY_TYPE_BOOKS": .books
        case "LIBRARY_TYPE_PHOTOS": .photos
        default: .other
        }
    }

    static func library(_ raw: EveyLibrary) -> MediaLibrary {
        let kind = libraryKind(raw.type)
        let media: MediaKind = switch kind {
        case .movies: .movie
        case .shows: .series
        case .photos: .photo
        case .books: .book
        default: .unknown
        }
        return MediaLibrary(id: raw.id, name: raw.name, kind: media, libraryKind: kind)
    }

    /// `seriesID` is filled by the caller when it is known: an episode's own `parentId` is its season.
    static func item(
        _ raw: EveyMedia,
        seriesID: String? = nil,
        queueKind: PlaybackQueueKind = .resume,
        as override: MediaKind? = nil
    ) -> MediaItem? {
        guard let kind = override ?? kind(raw.type) else { return nil }
        let streams = raw.streams ?? []
        let position = seconds(raw.userData?.positionMs) ?? 0
        let runtime = seconds(raw.durationMs) ?? seconds(raw.userData?.durationMs)
        let resolvedSeries: String? = switch kind {
        case .season: seriesID ?? raw.parentId
        case .episode: seriesID
        default: nil
        }
        return MediaItem(
            id: raw.id,
            name: raw.title ?? "",
            kind: kind,
            overview: raw.overview,
            year: raw.year,
            runtime: runtime,
            officialRating: raw.officialRating,
            genres: raw.genres ?? [],
            seriesName: raw.seriesTitle,
            seasonIndex: kind == .season ? raw.indexNumber : (kind == .episode ? raw.seasonIndexNumber : nil),
            episodeIndex: kind == .episode ? raw.indexNumber : nil,
            playbackPosition: position,
            unplayedCount: nil,
            isPlayed: raw.userData?.played ?? false,
            primaryImageTag: artTag,
            thumbImageTag: artTag,
            backdropImageTag: artTag,
            backdropImageTags: [artTag],
            logoImageTag: raw.hasLogo ? artTag : nil,
            parentBackdropItemID: nil,
            parentThumbItemID: nil,
            parentThumbImageTag: nil,
            parentLogoItemID: nil,
            parentLogoImageTag: nil,
            seriesThumbImageTag: nil,
            seriesID: resolvedSeries,
            imageItemID: nil,
            queueKind: queueKind,
            videoRange: videoRange(streams),
            audioFormat: audioFormat(streams),
            communityRating: raw.communityRating,
            dateCreated: date(raw.createdAt),
            lastPlayedDate: date(raw.userData?.lastPlayedAt),
            playCount: raw.userData?.playCount ?? 0,
            videoResolution: resolution(streams),
            hasClosedCaptions: streams.contains { $0.isSubtitle && $0.isHearingImpaired == true },
            hasAudioDescription: streams.contains { $0.isAudio && $0.isVisualImpaired == true },
            sourceBitrate: raw.bitrate.map { Int($0.value) }.flatMap { $0 > 0 ? $0 : nil },
            tmdbID: raw.providerIds?["tmdb"].flatMap(Int.init),
            tvdbID: (raw.providerIds?["thetvdb"] ?? raw.providerIds?["tvdb"]).flatMap(Int.init),
            imdbID: raw.providerIds?["imdb"],
            premiereDate: date(raw.premiereDate),
            mediaSourceCount: 1
        )
    }

    static func videoRange(_ streams: [EveyStream]) -> VideoRange {
        guard let video = streams.first(where: \.isVideo) else { return .sdr }
        switch video.colorTransfer {
        case "smpte2084": return .hdr10
        case "arib-std-b67": return .hlg
        default: return .sdr
        }
    }

    static func audioFormat(_ streams: [EveyStream]) -> AudioFormat {
        let audio = streams.filter(\.isAudio)
        if audio.contains(where: { ($0.title ?? "").localizedCaseInsensitiveContains("atmos") }) { return .atmos }
        let channels = audio.compactMap(\.channels).max() ?? 0
        if channels > 2 { return .surround }
        return channels > 0 ? .stereo : .unknown
    }

    static func resolution(_ streams: [EveyStream]) -> VideoResolution {
        guard let width = streams.first(where: \.isVideo)?.width, width > 0 else { return .unknown }
        if width >= 3000 { return .fourK }
        return width >= 1200 ? .hd : .sd
    }

    /// Tracks are numbered within their kind from 0, in the order the item lists them.
    static func tracks(_ streams: [EveyStream], kind: MediaTrack.Kind) -> [MediaTrack] {
        let matching = streams.filter { kind == .audio ? $0.isAudio : $0.isSubtitle }
        return matching.enumerated().map { offset, stream in
            let language = (stream.language ?? "").isEmpty || stream.language == "und" ? nil : stream.language
            var title = (stream.title ?? "").isEmpty ? (language ?? "Track \(offset + 1)") : stream.title ?? ""
            if (stream.title ?? "").isEmpty, kind == .audio, let codec = stream.codec, !codec.isEmpty {
                title += " · \(codec.uppercased())"
            }
            return MediaTrack(
                id: offset,
                kind: kind,
                language: language,
                title: title,
                codec: stream.codec,
                isSelected: stream.isDefault == true,
                isDefault: stream.isDefault == true
            )
        }
    }

    static func credits(_ people: [EveyPerson], artwork: (String?) -> URL?) -> [CreditPerson] {
        people.enumerated().compactMap { offset, person in
            guard let id = person.id, let name = person.name, !name.isEmpty else { return nil }
            let role: String
            switch person.type {
            case "PERSON_TYPE_DIRECTOR": role = "Director"
            case "PERSON_TYPE_WRITER": role = "Writer"
            case "PERSON_TYPE_PRODUCER": role = "Producer"
            default: role = (person.role ?? "").isEmpty ? "Cast" : person.role ?? "Cast"
            }
            let rank: Int = switch person.type {
            case "PERSON_TYPE_DIRECTOR": 1
            case "PERSON_TYPE_WRITER": 3
            case "PERSON_TYPE_PRODUCER": 4
            default: 0
            }
            return CreditPerson(
                id: id,
                name: name,
                roleLabel: role,
                imageTag: nil,
                rank: rank * 1000 + (person.sortOrder ?? offset),
                imageURL: artwork(person.thumbUrl)
            )
        }
    }
}

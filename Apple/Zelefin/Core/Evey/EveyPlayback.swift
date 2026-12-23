import Foundation

enum EveyPlayback {
    /// What the active player can take, sent so the server decides between direct play and a transcode.
    /// MPV opens nearly anything, so it gets the wide list and MKV files direct play untouched.
    private static var capabilities: [(String, String?)] {
        if PlaybackPreferences.playerEngine == .mpv {
            return [
                ("videoCodecs", "h264,hevc,av1,vp9,vp8,mpeg4,mpeg2video,vc1,h263"),
                ("audioCodecs", "aac,ac3,eac3,mp3,flac,alac,opus,vorbis,dts,truehd,pcm_s16le,pcm_s24le,mp2"),
                ("containers", "mkv,matroska,webm,mp4,mov,m4v,avi,ts,mpegts"),
                ("maxAudioChannels", "8")
            ]
        }
        return [
            ("videoCodecs", "h264,hevc"),
            ("audioCodecs", "aac,ac3,eac3,mp3,flac,alac"),
            ("containers", "mp4,mov,m4v"),
            ("maxAudioChannels", "8")
        ]
    }

    static func plan(
        api: EveyAPI,
        item: MediaItem,
        audioIndex: Int?,
        subtitleIndex: Int?,
        allowDirectPlay: Bool,
        maxBitrate: Int,
        startTime: TimeInterval?
    ) async throws -> PlaybackPlan {
        let resume = startTime ?? item.playbackPosition
        let raw = try await api.decode(EveyMedia.self, "/api/v1/media/\(item.id)")
        let streams = raw.streams ?? []
        let audioTracks = EveyMapper.tracks(streams, kind: .audio)
        let subtitleTracks = EveyMapper.tracks(streams, kind: .subtitle)
        let preferences = (try? await EveyLibraryClient(api: api, userID: api.profileID ?? "").playbackPreferences())
            ?? JellyfinPlaybackPreferences()
        let wantedAudio = NativeLanguage.alpha2(preferences.audioLanguage)
        let languageAudio = preferences.playDefaultAudioTrack || wantedAudio == nil ? nil
            : audioTracks.first(where: { NativeLanguage.alpha2($0.language) == wantedAudio })?.id
        let chosenAudio = audioIndex ?? languageAudio ?? audioTracks.first(where: \.isDefault)?.id ?? audioTracks.first?.id
        let serverSubtitle: Int? = subtitleIndex == -1 ? nil : subtitleIndex.flatMap { $0 >= 0 ? $0 : nil }
        let chosenSubtitle = PlaybackLanguage.startingSubtitleIndex(
            in: subtitleTracks,
            serverIndex: serverSubtitle ?? subtitleTracks.first(where: \.isDefault)?.id,
            mode: preferences.subtitleMode,
            preferredLanguage: preferences.subtitleLanguage,
            audioLanguage: audioTracks.first(where: { $0.id == chosenAudio })?.language,
            preferSDH: PlaybackPreferences.preferSDH,
            forcedByUser: subtitleIndex != nil
        )

        var query = capabilities + [
            ("audioTrack", chosenAudio.map(String.init)),
            ("subtitleTrack", chosenSubtitle.map(String.init)),
            ("maxBitrate", maxBitrate > 0 ? String(maxBitrate) : nil)
        ]
        let info = try? await api.decode(EveyPlaybackInfo.self, "/api/v1/media/\(item.id)/playback-info", query: query)
        let token = try await api.decode(
            EveyStreamToken.self, "/api/v1/media/\(item.id)/stream-token",
            query: [("purpose", "native")], method: "POST", body: Data("{}".utf8)
        ).token
        guard let token, !token.isEmpty else { throw ZelefinError.missingStreamURL }

        let directPlay = allowDirectPlay && info?.play_method == "direct_play"
        let url: URL?
        if directPlay {
            url = api.url("/api/v1/media/\(item.id)/stream", query: [("token", token)])
        } else {
            query.append(("token", token))
            if resume > 1 { query.append(("startSec", String(Int(resume)))) }
            url = api.url("/api/v1/media/\(item.id)/hls/master.m3u8", query: query)
        }
        guard let url else { throw ZelefinError.missingStreamURL }

        // Direct play opens the original file, so MPV reads its embedded subtitles itself. The server's
        // per-track sidecar endpoint extracts each one with a full pass over the file (40s+ on a big
        // MKV) and MPV waits on them before the first frame, so none are attached.
        let sidecars: [ExternalSubtitleSidecar] = []

        let runtime = EveyMapper.seconds(raw.durationMs) ?? item.runtime
        let chapters = await chapters(api: api, itemID: item.id, token: token)
        let segments = await skipSegments(api: api, itemID: item.id)
        let sessionID = (try? await api.decode(
            EveyPlaybackSession.self, "/api/v1/playback/start",
            method: "POST",
            body: api.json([
                "mediaItemId": item.id,
                "deviceName": DeviceIdentity.deviceName,
                "clientName": "Zelefin"
            ])
        ))?.id
        _ = runtime
        // MPV ignores the subtitle playlists in Evey's HLS, and a file beside the video isn't in the
        // video at all. Bitmap subtitles have no text form, so only direct play shows those.
        let onDemand: [ExternalSubtitleSidecar] = streams.filter(\.isSubtitle).enumerated().compactMap { offset, stream in
            guard !directPlay || stream.isExternal == true, !StreamURLBuilder.isBitmapSubtitle(stream.codec), offset < subtitleTracks.count,
                  let address = api.url("/api/v1/media/\(item.id)/subtitle/\(offset)", query: [("token", token)])
            else { return nil }
            let track = subtitleTracks[offset]
            return ExternalSubtitleSidecar(
                url: address, name: track.title, language: track.language, formatHint: "vtt",
                isForced: stream.isForced == true, isHearingImpaired: stream.isHearingImpaired == true,
                streamIndex: offset
            )
        }
        var plan = PlaybackPlan(
            item: item,
            streamURL: url,
            playSessionID: sessionID,
            mediaSourceID: nil,
            method: directPlay ? .directPlay : (info?.video_decision == "transcode" ? .transcode : .remux),
            container: directPlay ? (raw.containerFormat ?? "mp4") : "m3u8",
            videoCodec: info?.video_codec ?? streams.first(where: \.isVideo)?.codec,
            videoRange: EveyMapper.videoRange(streams),
            audioFormat: EveyMapper.audioFormat(streams),
            startTime: directPlay ? resume : 0,
            byteSize: raw.fileSize.map(\.value),
            extraHTTPHeaders: [:],
            audioTracks: PlaybackLanguage.selecting(audioTracks, selectedID: chosenAudio),
            subtitleTracks: PlaybackLanguage.selecting(subtitleTracks, selectedID: chosenSubtitle),
            externalSubtitles: sidecars,
            embeddedStreamIndices: [],
            chapters: chapters,
            trickplay: nil,
            bifPreviewURL: nil,
            skipSegments: segments,
            versions: [],
            isLive: false,
            liveStreamID: nil,
            clientOwnsPlayhead: !directPlay,
            sourceVideo: nil
        )
        plan.onDemandSubtitles = onDemand
        return plan
    }

    private static func chapters(api: EveyAPI, itemID: String, token: String) async -> [MediaChapter] {
        guard let list = try? await api.decode(EveyChapterList.self, "/api/v1/media/\(itemID)/chapters") else { return [] }
        return (list.chapters ?? []).enumerated().map { offset, chapter in
            MediaChapter(
                index: offset,
                name: chapter.title ?? chapter.name ?? "Chapter \(offset + 1)",
                startTime: EveyMapper.seconds(chapter.startMs) ?? 0,
                imageTag: nil
            )
        }
    }

    private static func skipSegments(api: EveyAPI, itemID: String) async -> [SkipSegment] {
        guard let list = try? await api.decode(EveySegmentList.self, "/api/v1/media/\(itemID)/segments") else { return [] }
        return (list.segments ?? []).compactMap { segment in
            let label = (segment.type ?? segment.kind ?? "").lowercased()
            let kind: SkipSegment.Kind
            if label.contains("intro") { kind = .intro }
            else if label.contains("outro") || label.contains("credit") { kind = .outro }
            else if label.contains("recap") { kind = .recap }
            else if label.contains("preview") { kind = .preview }
            else { return nil }
            guard let start = EveyMapper.seconds(segment.startMs) ?? Optional(0),
                  let end = EveyMapper.seconds(segment.endMs), end > start else { return nil }
            return SkipSegment(kind: kind, start: start, end: end)
        }
    }
}

/// Reports to Evey's own playback session so resume and watched state follow the profile.
final class EveyPlaybackReporter: PlaybackReporting {
    private let api: EveyAPI
    private let plan: PlaybackPlan
    private nonisolated(unsafe) var latest: (position: TimeInterval, isPaused: Bool) = (0, false)
    private nonisolated(unsafe) var heartbeat: Task<Void, Never>?

    init(api: EveyAPI, plan: PlaybackPlan) {
        self.api = api
        self.plan = plan
    }

    func started(at position: TimeInterval) async {
        latest = (position, false)
        await post()
        heartbeat?.cancel()
        // Keeps going while paused, so a remote "play" still arrives.
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                await self.post()
            }
        }
    }

    func progress(at position: TimeInterval, isPaused: Bool) async {
        let changed = isPaused != latest.isPaused
        latest = (position, isPaused)
        if changed { await post() }
    }

    func stopped(at position: TimeInterval) async {
        heartbeat?.cancel()
        heartbeat = nil
        latest = (position, true)
        await post()
        guard let id = plan.playSessionID else { return }
        _ = try? await api.data("POST", "/api/v1/playback/stop", body: api.json(["sessionId": id]))
    }

    private func post() async {
        struct Reply: Decodable { var remoteCommand: String? }
        guard let id = plan.playSessionID,
              let body = try? api.json(["sessionId": id, "positionMs": Int(latest.position * 1000), "isPaused": latest.isPaused]),
              let reply = try? await api.decode(Reply.self, "/api/v1/playback/progress", method: "POST", body: body),
              let command = reply.remoteCommand, !command.isEmpty
        else { return }
        await Self.obey(command)
    }

    /// The command names Evey's own web player understands.
    @MainActor
    private static func obey(_ command: String) {
        switch command {
        case "pause": RemoteControlHub.shared.apply(.pause)
        case "play": RemoteControlHub.shared.apply(.play)
        case "stop": RemoteControlHub.shared.apply(.stop)
        default:
            guard command.hasPrefix("message:") else { return }
            SessionMessageCenter.present(
                SessionDisplayMessage(id: UUID().uuidString, header: "Message", text: String(command.dropFirst("message:".count)), timeoutMs: 8000)
            )
        }
    }
}

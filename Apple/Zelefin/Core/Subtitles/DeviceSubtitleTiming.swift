import Foundation
import JellyfinAPI
import Network

/// Measures device subtitles against the file being played while it plays, against a subtitle the file
/// already has or, failing that, against its speech. The result is kept per version of the title.
@MainActor
enum DeviceSubtitleTiming {
    /// Names one version of a title. Media source IDs are unique, and survive a change of server address.
    nonisolated static func version(of plan: PlaybackPlan) -> String {
        plan.streamURL.isFileURL ? "download:\(plan.item.id)" : "stream:\(plan.mediaSourceID ?? plan.item.id)"
    }

    /// `changed` gets each file whose copy for the player was rewritten.
    static func measure(plan: PlaybackPlan, session: SessionStore, changed: (URL) -> Void) async {
        guard !plan.isLive else { return }
        let version = version(of: plan)
        let pending = DeviceSubtitleStore.entries(for: plan.item)
            .filter { DeviceSubtitleStore.timing(of: $0, version: version) == nil }
        guard !pending.isEmpty else { return }

        // Let playback get going first.
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled else { return }
        let source = await Source.find(for: plan, session: session)
        var references: [URL: [SubtitleTiming.Cue]] = [:]
        var heard: [SubtitleTiming.SpeechWindow]?

        for entry in pending {
            let file = DeviceSubtitleStore.url(for: entry)
            let cues = await inBackground { (try? Data(contentsOf: file)).map(SubtitleTiming.cues(in:)) ?? [] }
            guard cues.count >= 12 else { continue }
            var fix: SubtitleTiming.Correction?
            var compared = false
            var how = "a subtitle in the file"

            if let reference = source.reference(for: entry.language) {
                if references[reference] == nil { references[reference] = await fetch(reference) }
                if let known = references[reference], known.count >= 12 {
                    compared = true
                    fix = await inBackground { SubtitleTiming.align(downloaded: cues, reference: known) }
                }
            }
            if fix == nil, let audio = source.audio {
                if heard == nil, await source.mayListen() {
                    heard = await MPVPlayback.listen(
                        url: audio, headers: source.headers, track: source.audioTrack,
                        starts: SubtitleTiming.listeningStarts(for: cues)
                    )
                }
                if let heard, heard.count >= 4 {
                    compared = true
                    how = "speech"
                    fix = await inBackground { SubtitleTiming.align(downloaded: cues, speech: heard) }
                }
            }
            // With nothing to compare against this time, the next play tries again.
            guard !Task.isCancelled else { return }
            guard compared else { continue }
            if let fix {
                ZelefinLog.info("Subtitle", "Timed \"\(entry.name)\" against \(how): \(String(format: "%+.2f", fix.delay))s, rate ×\(String(format: "%.4f", fix.scale))")
            } else {
                ZelefinLog.info("Subtitle", "No confident timing for \"\(entry.name)\"; left as it is")
            }
            DeviceSubtitleStore.saveTiming(fix ?? .identity, of: entry, version: version)
            if DeviceSubtitleStore.stageTiming(entry, version: version) {
                changed(DeviceSubtitleStore.sidecar(entry).url)
            }
        }
    }

    private static func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .utility, operation: work).value
    }

    private static func fetch(_ url: URL) async -> [SubtitleTiming.Cue]? {
        // Taking text out of a large file can take the server a while.
        let request = URLRequest(url: url, timeoutInterval: 120)
        guard let (data, response) = try? await JellyfinNetworking.apiData(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await inBackground { SubtitleTiming.cues(in: data) }
    }

    @MainActor
    private struct Source {
        var subtitles: [ExternalSubtitleSidecar] = []
        var audio: URL?
        var headers: [String: String] = [:]
        var audioTrack: Int?

        static func find(for plan: PlaybackPlan, session: SessionStore) async -> Source {
            var source = Source()
            let id = plan.item.id
            let isFile = plan.method == .directPlay || plan.streamURL.isFileURL
            if isFile { source.audio = plan.streamURL }
            source.headers = plan.extraHTTPHeaders

            if !plan.streamURL.isFileURL {
                if let evey = session.eveyLibrary {
                    // The token playback already holds opens the same file and its subtitles.
                    let token = URLComponents(url: plan.streamURL, resolvingAgainstBaseURL: false)?
                        .queryItems?.first { $0.name == "token" }?.value
                    guard token != nil else { return source }
                    if !isFile { source.audio = evey.api.url("/api/v1/media/\(id)/stream", query: [("token", token)]) }
                    source.subtitles = plan.onDemandSubtitles
                    if isFile, let media = try? await evey.api.decode(EveyMedia.self, "/api/v1/media/\(id)") {
                        source.subtitles = (media.streams ?? []).filter(\.isSubtitle).enumerated().compactMap { offset, stream in
                            guard !StreamURLBuilder.isBitmapSubtitle(stream.codec),
                                  let url = evey.api.url("/api/v1/media/\(id)/subtitle/\(offset)", query: [("token", token)])
                            else { return nil }
                            return ExternalSubtitleSidecar(
                                url: url, name: stream.title ?? "", language: stream.language, formatHint: "vtt",
                                isForced: stream.isForced == true, isHearingImpaired: stream.isHearingImpaired == true,
                                streamIndex: offset
                            )
                        }
                    }
                    if let chosen = plan.audioTracks.firstIndex(where: \.isSelected) { source.audioTrack = chosen + 1 }
                } else {
                    var builder: StreamURLBuilder?
                    var dto: BaseItemDto?
                    if let jellyfin = session.jellyfinLibrary, let client = session.client {
                        builder = StreamURLBuilder(client: client)
                        dto = try? await jellyfin.itemDTO(id: id).dto
                    } else if let emby = session.embyLibrary {
                        builder = StreamURLBuilder(serverURL: emby.api.serverURL, accessToken: emby.api.accessToken)
                        dto = try? await emby.itemDTO(id: id)
                    }
                    let sources = dto?.mediaSources ?? []
                    if let builder, let file = sources.first(where: { $0.id == plan.mediaSourceID }) ?? (plan.mediaSourceID == nil ? sources.first : nil) {
                        source.subtitles = builder.textSubtitles(itemID: id, source: file)
                        if !isFile, let fileID = file.id { source.audio = builder.originalURL(itemID: id, sourceID: fileID) }
                        let audio = (file.mediaStreams ?? []).filter { $0.type == .audio }
                        let chosen = plan.audioTracks.first(where: \.isSelected)?.id
                        if let index = audio.firstIndex(where: { $0.index == chosen }) { source.audioTrack = index + 1 }
                    } else {
                        source.subtitles = plan.externalSubtitles.filter { !DeviceSubtitleStore.isDevice($0) } + plan.onDemandSubtitles
                    }
                }
            }
            if let audio = source.audio, !audio.isFileURL {
                source.headers.merge(PlaybackHTTPHeaders.fields(for: audio)) { planned, _ in planned }
            }
            return source
        }

        /// Same language where there is one. Forced tracks are too sparse to measure against.
        func reference(for language: String) -> URL? {
            let wanted = NativeLanguage.alpha2(language)
            func rank(_ track: ExternalSubtitleSidecar) -> Int {
                (wanted != nil && NativeLanguage.alpha2(track.language) == wanted ? 0 : 2) + (track.isHearingImpaired ? 1 : 0)
            }
            return subtitles
                .filter { !$0.isForced && !$0.name.localizedCaseInsensitiveContains("forced") && !$0.name.localizedCaseInsensitiveContains("signs") }
                .min { rank($0) < rank($1) }?.url
        }

        /// Listening streams several minutes of the file on top of playback, so not over mobile data.
        func mayListen() async -> Bool {
            guard let audio else { return false }
            if audio.isFileURL { return true }
            return await Self.onUnmeteredNetwork()
        }

        private nonisolated static func onUnmeteredNetwork() async -> Bool {
            let monitor = NWPathMonitor()
            defer { monitor.cancel() }
            let paths = AsyncStream<Bool> { continuation in
                monitor.pathUpdateHandler = { continuation.yield(!$0.isExpensive && !$0.isConstrained) }
            }
            monitor.start(queue: .global(qos: .utility))
            for await unmetered in paths { return unmetered }
            return false
        }
    }
}

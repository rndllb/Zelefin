import Foundation
import JellyfinAPI

struct StreamURLBuilder: Sendable {
    private let endpoint: @Sendable () -> (url: URL, token: String?)

    init(client: JellyfinClient) {
        endpoint = { (client.configuration.url, client.accessToken) }
    }

    /// Emby serves subtitle sidecars at the same paths.
    init(serverURL: URL, accessToken: String?) {
        endpoint = { (serverURL, accessToken) }
    }

    private var serverURL: URL { endpoint().url }
    private var accessToken: String? { endpoint().token }

    func url(itemID: String, source: MediaSourceInfo) throws -> URL {
        let method = ItemMapper.playbackMethod(from: source)
        if method != .directPlay, let transcodingPath = source.transcodingURL {
            guard let url = ServerURL.resolve(base: serverURL, path: transcodingPath, token: accessToken) else {
                throw ZelefinError.missingStreamURL
            }
            return url
        }

        let container = StreamContainer.pathExtension(from: source)
        let query = Self.directPlayQuery(
            sourceID: source.id,
            token: accessToken,
            liveStreamID: source.liveStreamID
        )

        guard let url = ServerURL.resolve(
            base: serverURL,
            path: "/Videos/\(itemID)/stream.\(container)?\(query)"
        ) else {
            throw ZelefinError.missingStreamURL
        }
        return url
    }

    static func directPlayQuery(sourceID: String?, token: String?, liveStreamID: String?) -> String {
        var query = "static=true"
        if let sourceID, !sourceID.isEmpty {
            query += "&mediaSourceId=\(sourceID)"
        }
        if let liveStreamID, !liveStreamID.isEmpty {
            let encoded = liveStreamID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? liveStreamID
            query += "&liveStreamId=\(encoded)"
        }
        if let token, !token.isEmpty {
            query += "&api_key=\(token)"
        }
        return query
    }

    func externalSubtitles(itemID: String, source: MediaSourceInfo) -> [ExternalSubtitleSidecar] {
        guard let sourceID = source.id, !sourceID.isEmpty else { return [] }
        let base = serverURL
        let token = accessToken
        return (source.mediaStreams ?? []).compactMap { stream in
            Self.sidecar(from: stream, itemID: itemID, mediaSourceID: sourceID, base: base, token: token)
        }
    }

    /// Text subtitles inside a video the server is converting. They're only in the HLS subtitle
    /// playlists, which MPV ignores, so they're fetched as files once picked.
    func onDemandSubtitles(itemID: String, source: MediaSourceInfo) -> [ExternalSubtitleSidecar] {
        guard let sourceID = source.id, !sourceID.isEmpty else { return [] }
        return (source.mediaStreams ?? []).compactMap { stream in
            guard stream.type == .subtitle, let index = stream.index, !Self.isExternalStream(stream),
                  !Self.isBitmapSubtitle(stream.codec),
                  let url = Self.subtitleURL(
                      itemID: itemID, mediaSourceID: sourceID, index: index, format: "vtt",
                      deliveryPath: nil, base: serverURL, token: accessToken
                  )
            else { return nil }
            return ExternalSubtitleSidecar(
                url: url,
                name: stream.displayTitle ?? stream.title ?? stream.language ?? "Subtitle",
                language: stream.language,
                formatHint: "vtt",
                isForced: stream.isForced == true,
                isHearingImpaired: stream.isHearingImpaired == true,
                streamIndex: index
            )
        }
    }

    /// Every text subtitle of a file, inside it or beside it.
    func textSubtitles(itemID: String, source: MediaSourceInfo) -> [ExternalSubtitleSidecar] {
        externalSubtitles(itemID: itemID, source: source).filter { sidecar in
            !Self.isBitmapSubtitle(source.mediaStreams?.first { $0.index == sidecar.streamIndex }?.codec)
        } + onDemandSubtitles(itemID: itemID, source: source)
    }

    /// The file itself, whatever the server is sending the player.
    func originalURL(itemID: String, sourceID: String) -> URL? {
        let query = Self.directPlayQuery(sourceID: sourceID, token: accessToken, liveStreamID: nil)
        return ServerURL.resolve(base: serverURL, path: "/Videos/\(itemID)/stream?\(query)")
    }

    /// Pictures rather than text, so there is no file to make from them.
    static func isBitmapSubtitle(_ codec: String?) -> Bool {
        let codec = (codec ?? "").lowercased()
        return ["pgs", "vobsub", "dvdsub", "dvd_sub", "dvb", "xsub"].contains { codec.contains($0) }
    }

    /// Server stream indices of the streams inside the file itself, in file order. Sidecar subtitles
    /// take indices of their own (usually the first ones), which shifts every embedded stream.
    static func embeddedStreamIndices(source: MediaSourceInfo) -> [Int] {
        (source.mediaStreams ?? [])
            .filter { !isExternalStream($0) }
            .compactMap(\.index)
            .sorted()
    }

    private static func isExternalStream(_ stream: MediaStream) -> Bool {
        stream.isExternal == true || stream.isExternalURL == true
    }

    static func subtitleExtension(codec: String?) -> String {
        switch (codec ?? "").lowercased() {
        case "vtt", "webvtt": "vtt"
        case "ass": "ass"
        case "ssa": "ssa"
        default: "srt"
        }
    }

    static func isExternalSubtitle(_ stream: MediaStream) -> Bool {
        guard stream.type == .subtitle, stream.index != nil else { return false }
        return stream.isExternal == true || stream.isExternalURL == true
    }

    private static func sidecar(
        from stream: MediaStream,
        itemID: String,
        mediaSourceID: String,
        base: URL,
        token: String?
    ) -> ExternalSubtitleSidecar? {
        guard isExternalSubtitle(stream), let index = stream.index else { return nil }
        let format = subtitleExtension(codec: stream.codec)
        guard let url = subtitleURL(
            itemID: itemID,
            mediaSourceID: mediaSourceID,
            index: index,
            format: format,
            deliveryPath: stream.deliveryURL,
            base: base,
            token: token
        ) else {
            return nil
        }
        let name = stream.displayTitle ?? stream.title ?? stream.language ?? "Subtitle"
        return ExternalSubtitleSidecar(
            url: url,
            name: name,
            language: stream.language,
            formatHint: format,
            isForced: stream.isForced == true,
            isHearingImpaired: stream.isHearingImpaired == true,
            streamIndex: index
        )
    }

    private static func subtitleURL(
        itemID: String,
        mediaSourceID: String,
        index: Int,
        format: String,
        deliveryPath: String?,
        base: URL,
        token: String?
    ) -> URL? {
        if let deliveryPath, !deliveryPath.isEmpty {
            return ServerURL.resolve(base: base, path: deliveryPath, token: token)
        }
        var path = "/Videos/\(itemID)/\(mediaSourceID)/Subtitles/\(index)/Stream.\(format)"
        if let token, !token.isEmpty {
            path += "?api_key=\(token)"
        }
        return ServerURL.resolve(base: base, path: path)
    }
}

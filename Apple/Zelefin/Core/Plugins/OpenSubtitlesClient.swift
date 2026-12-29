import Foundation
import Get
import JellyfinAPI

enum JellyfinPluginCatalog {
    struct Entry: Equatable, Sendable {
        let name: String
        let isEnabled: Bool
    }

    /// Every plugin the server lists, with whether it runs. Deleted and superseded copies are left out:
    /// they sit beside the version that replaced them and would read as a second, disabled install.
    static func entries(client: JellyfinClient) async -> [Entry] {
        guard let plugins = try? await client.send(Paths.getPlugins).value else { return [] }
        return plugins.compactMap { plugin in
            guard let name = plugin.name else { return nil }
            switch plugin.status {
            case .deleted, .superseded, .superceded:
                return nil
            case .disabled, .malfunctioned, .notSupported:
                return Entry(name: name, isEnabled: false)
            case .active, .restart, nil:
                return Entry(name: name, isEnabled: true)
            }
        }
    }

    static func activeNames(client: JellyfinClient) async -> [String] {
        await entries(client: client).filter(\.isEnabled).map(\.name)
    }
}

/// Whether a plugin is on the server and running.
/// Prefer the administrator `/Plugins` list; when that is empty (non-admins), probe plugin routes.
enum PluginPresence: Equatable, Sendable {
    case notInstalled
    case disabled
    case enabled

    var label: String {
        switch self {
        case .notInstalled: "Not Installed"
        case .disabled: "Disabled"
        case .enabled: "Enabled"
        }
    }

    /// The strongest state among the plugin's entries, so an old disabled copy never hides the running one.
    static func of(_ matches: (String) -> Bool, in entries: [JellyfinPluginCatalog.Entry]) -> PluginPresence {
        let mine = entries.filter { matches($0.name) }
        if mine.contains(where: \.isEnabled) { return .enabled }
        return mine.isEmpty ? .notInstalled : .disabled
    }

    /// `/Plugins` is admin-only. A probe that is not 404 means the plugin's controller is loaded (enabled).
    static func resolving(from entries: [JellyfinPluginCatalog.Entry], matches: (String) -> Bool, reachable: Bool) -> PluginPresence {
        let listed = of(matches, in: entries)
        if listed != .notInstalled { return listed }
        return reachable ? .enabled : .notInstalled
    }
}

enum JellyfinPluginProbe {
    /// True when a plugin-owned path answers with anything other than 404 (403/405 count as installed).
    static func isReachable(client: JellyfinClient, paths: [String]) async -> Bool {
        for path in paths {
            if let status = await status(client: client, path: path), status != 404 {
                return true
            }
        }
        return false
    }

    private static func status(client: JellyfinClient, path: String) async -> Int? {
        guard let url = ServerURL.resolve(base: client.configuration.url, path: path, token: client.accessToken) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if let token = client.accessToken {
            request.setValue("MediaBrowser Token=\"\(token)\"", forHTTPHeaderField: "Authorization")
            request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
        do {
            let (_, response) = try await JellyfinNetworking.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode
        } catch {
            return nil
        }
    }
}

enum OpenSubtitlesPlugin {
    static func isInstalled(names: [String]) -> Bool {
        names.contains { name in
            let compact = name.lowercased().filter(\.isLetter)
            return compact.contains("opensubtitles")
        }
    }
}

enum RemoteSubtitleOffer {
    /// Jellyfin lets administrators and users with Edit Subtitles manage remote subtitles.
    static func canManageSubtitles(isAdministrator: Bool, enableSubtitleManagement: Bool) -> Bool {
        isAdministrator || enableSubtitleManagement
    }

    /// `/Plugins` is often admin-only. An empty list is not proof Open Subtitles is missing.
    static func pluginAvailable(
        listed: Bool,
        catalogNames: [String],
        canManageSubtitles: Bool,
        canListPlugins: Bool
    ) -> Bool {
        if listed { return true }
        if !catalogNames.isEmpty { return false }
        if canListPlugins { return false }
        return canManageSubtitles
    }

    static func shouldShowAddSubtitles(
        canManageSubtitles: Bool,
        pluginAvailable: Bool,
        supportsRemote: Bool
    ) -> Bool {
        canManageSubtitles && pluginAvailable && supportsRemote
    }
}

enum SubtitleCatalogRefresh {
    static let itemIDKey = "itemID"

    static func shouldRefreshDetail(
        detailItemID: String,
        episodeIDs: [String],
        savedItemID: String
    ) -> Bool {
        savedItemID == detailItemID || episodeIDs.contains(savedItemID)
    }

    static func postSaved(itemID: String) {
        NotificationCenter.default.post(
            name: .zelefinSubtitlesSaved,
            object: nil,
            userInfo: [itemIDKey: itemID]
        )
    }
}

extension Notification.Name {
    static let zelefinSubtitlesSaved = Notification.Name("zelefin.subtitlesSaved")
}

struct SubtitleSearchLanguage: Hashable, Identifiable, Sendable {
    let code: String
    let name: String

    var id: String { code }

    static let choices: [SubtitleSearchLanguage] = {
        let codes = [
            "en", "es", "fr", "de", "it", "pt", "nl", "sv", "nb", "da", "fi",
            "pl", "cs", "hu", "ro", "el", "tr", "ru", "uk", "ar", "he", "hi",
            "ja", "ko", "zh",
        ]
        var seen = Set<String>()
        var list: [SubtitleSearchLanguage] = []
        for code in preferredCodes + codes {
            let normalized = code.lowercased()
            guard seen.insert(normalized).inserted else { continue }
            list.append(SubtitleSearchLanguage(code: normalized, name: displayName(for: normalized)))
        }
        return list
    }()

    static var preferred: SubtitleSearchLanguage {
        let stored = PlaybackPreferences.subtitleLanguageCode
        if stored != PlaybackLanguage.offCode,
           stored != PlaybackLanguage.automaticCode,
           let match = choices.first(where: { $0.code == stored })
        {
            return match
        }
        return choices.first ?? SubtitleSearchLanguage(code: "en", name: "English")
    }

    private static var preferredCodes: [String] {
        Locale.preferredLanguages.compactMap { identifier in
            Locale(identifier: identifier).language.languageCode?.identifier
        }
    }

    private static func displayName(for code: String) -> String {
        let name = Locale.current.localizedString(forLanguageCode: code)
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return code.uppercased()
        }
        return trimmed.localizedCapitalized
    }
}

struct RemoteSubtitleMatch: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let detail: String
    let isHashMatch: Bool
    let downloadCount: Int

    init(id: String, title: String, detail: String, isHashMatch: Bool, downloadCount: Int = 0) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isHashMatch = isHashMatch
        self.downloadCount = downloadCount
    }

    init?(_ info: RemoteSubtitleInfo) {
        let subtitleID = info.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !subtitleID.isEmpty else { return nil }
        id = subtitleID
        let release = info.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        title = release.isEmpty ? "Subtitle" : release
        isHashMatch = info.isHashMatch == true
        downloadCount = info.downloadCount ?? 0
        detail = Self.detailLine(from: info)
    }

    private static func detailLine(from info: RemoteSubtitleInfo) -> String {
        var parts: [String] = []
        if let provider = info.providerName, !provider.isEmpty {
            parts.append(provider)
        }
        if let format = info.format, !format.isEmpty {
            parts.append(format.uppercased())
        }
        if info.isHashMatch == true {
            parts.append("Hash match")
        }
        if info.isHearingImpaired == true {
            parts.append("SDH")
        }
        if info.isForced == true {
            parts.append("Forced")
        }
        if info.isMachineTranslated == true || info.isAiTranslated == true {
            parts.append("Translated")
        }
        if let count = info.downloadCount, count > 0 {
            parts.append("\(count.formatted()) downloads")
        }
        return parts.joined(separator: " · ")
    }
}

/// Remote subtitle search: Jellyfin's Open Subtitles plugin or Emby's own subtitle providers.
protocol RemoteSubtitleSearching: Sendable {
    func search(itemID: String, language: String, perfectMatch: Bool) async throws -> [RemoteSubtitleMatch]
    func download(itemID: String, subtitleID: String, userID: String) async throws
}

struct OpenSubtitlesClient: RemoteSubtitleSearching {
    private let client: JellyfinClient

    init(client: JellyfinClient) {
        self.client = client
    }

    func isInstalled() async -> Bool {
        OpenSubtitlesPlugin.isInstalled(names: await JellyfinPluginCatalog.activeNames(client: client))
    }

    func search(itemID: String, language: String, perfectMatch: Bool) async throws -> [RemoteSubtitleMatch] {
        do {
            let results = try await client.send(
                Paths.searchRemoteSubtitles(
                    itemID: itemID,
                    language: language,
                    isPerfectMatch: perfectMatch ? true : nil
                )
            ).value
            return results.compactMap(RemoteSubtitleMatch.init)
        } catch let APIError.unacceptableStatusCode(status) where status == 401 || status == 403 {
            throw ZelefinError.server("This account cannot search subtitles on this server.")
        } catch let APIError.unacceptableStatusCode(status) where status == 404 {
            throw ZelefinError.server("Jellyfin could not find this title.")
        }
    }

    func download(itemID: String, subtitleID: String, userID: String) async throws {
        let before = await subtitleKeys(itemID: itemID, userID: userID)
        do {
            _ = try await client.send(
                Paths.downloadRemoteSubtitles(itemID: itemID, subtitleID: subtitleID)
            )
        } catch let APIError.unacceptableStatusCode(status) where status == 401 || status == 403 {
            throw ZelefinError.server("This account cannot download subtitles on this server.")
        } catch let APIError.unacceptableStatusCode(status) where status == 404 {
            throw ZelefinError.server("Jellyfin could not download that subtitle.")
        }
        await refreshItem(itemID: itemID)
        guard !userID.isEmpty else { return }
        await waitForSubtitleChange(itemID: itemID, userID: userID, from: before)
    }

    private func refreshItem(itemID: String) async {
        _ = try? await client.send(
            Paths.refreshItem(
                itemID: itemID,
                parameters: .init(
                    metadataRefreshMode: .validationOnly,
                    imageRefreshMode: MetadataRefreshMode.none
                )
            )
        )
    }

    private func waitForSubtitleChange(itemID: String, userID: String, from baseline: [String]) async {
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(400))
            let next = await subtitleKeys(itemID: itemID, userID: userID)
            if next != baseline {
                return
            }
        }
    }

    func subtitleKeys(itemID: String, userID: String) async -> [String] {
        let result = try? await client.send(
            Paths.getItems(
                parameters: .init(
                    userID: userID.isEmpty ? nil : userID,
                    limit: 1,
                    fields: [.mediaStreams, .mediaSources],
                    ids: [itemID],
                    enableTotalRecordCount: false,
                    enableImages: false
                )
            )
        ).value
        let item = result?.items?.first
        let streams = item?.mediaStreams ?? item?.mediaSources?.first?.mediaStreams ?? []
        return streams.compactMap { stream in
            guard stream.type == .subtitle, let index = stream.index else { return nil }
            return "\(index)|\(stream.codec ?? "")|\(stream.isExternal == true)"
        }
    }
}

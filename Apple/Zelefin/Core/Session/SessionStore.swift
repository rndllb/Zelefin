import Foundation
import JellyfinAPI
import Network
import Observation
import UIKit

@MainActor
@Observable
final class SessionStore {
    private let vault = SessionVault()
    private let probe = ServerProbe()
    private let snapshotStore: any HomeSnapshotStoring
    private let itemDetailStore: any ItemDetailSnapshotStoring
    private let catalogStore: any CatalogSnapshotStoring
    private var itemDetailMemory: [String: ItemDetailSnapshot] = [:]
    private var prefetchTask: Task<Void, Never>?

    private(set) var session: SavedSession?
    private(set) var accounts: [SavedSession] = []
    private(set) var client: JellyfinClient?
    private(set) var library: (any LibraryServing)? {
        didSet {
            // Leaving an Evey account also leaves its watch-together room.
            if let old = oldValue as? EveyLibraryClient, old !== library as? EveyLibraryClient {
                Task { await old.watchRoom.leave() }
            }
            UnstartedShows.shared.use(library)
            PluginSettings.eveyRequests = (library as? EveyLibraryClient).map { EveyRequestClient(api: $0.api) }
        }
    }
    /// Silo sign-in waiting for "Who's watching?".
    private(set) var pendingSiloSignIn: SiloPendingSignIn?
    /// Household profiles of the signed-in Silo account, when Zelefin signed in through Silo.
    private(set) var siloProfiles: [SiloProfile] = []
    private(set) var siloAvatarUploadEnabled = false
    private var siloClient: SiloAccountClient?
    /// Evey sign-in waiting for "Who's watching?".
    private(set) var pendingEveySignIn: EveyPendingSignIn?
    private var eveyProfileTask: Task<Void, Never>?
    private(set) var isRestoring = true
    private(set) var needsFirstRunSetup = false
    private(set) var serverName: String?
    private(set) var homeLayout = HomeLayout(featured: [], sections: [])
    private(set) var libraries: [MediaLibrary] = []
    private(set) var homeError: String?
    /// Set when the server revoked the active session and we signed out
    /// automatically. Shown on the login screen so the user knows why.
    var authNotice: String?
    private(set) var isLoadingHome = false
    private(set) var introSkipperPresence = PluginPresence.notInstalled
    private(set) var theIntroDBPresence = PluginPresence.notInstalled
    /// Whether offline downloads are offered for the active session.
    private(set) var downloadsAvailable = true
    private(set) var openSubtitlesAvailable = false
    private(set) var jellyfinEnhancedAvailable = false
    /// Plugin dashboard switch `Enable "Remove from Continue Watching"`.
    private(set) var jellyfinEnhancedRemoveContinueWatching = false
    private(set) var companionAvailable = false
    private(set) var isAdministrator = false
    private(set) var enableSubtitleManagement = false
    var syncPlayGroupID: String?
    var syncPlayGroupName: String?
    var syncPlayPlaylistItemID: String?
    var pendingPlayerItem: MediaItem?
    /// Last title the player started. Drives the native tab-bar mini player after the full player dismisses.
    /// Persisted per account so it comes back after reopen and cold start.
    var nowPlayingItem: MediaItem? {
        didSet { persistNowPlaying() }
    }
    var incomingSessionMessage: SessionDisplayMessage?
    /// Library tab cards, covers, and counts. Kept for the life of the process so revisiting
    /// the tab does not refetch; a force quit or an account switch starts fresh.
    var libraryPage = LibraryPageCache()
    /// A Library refresh outlives the tab, so a slow one finishes instead of restarting on every visit.
    @ObservationIgnored var isRefreshingLibraryPage = false

    func presentNowPlaying() {
        guard let nowPlayingItem else { return }
        pendingPlayerItem = nowPlayingItem
    }

    /// Every Play button opens the one root player, so closing it always shrinks into the mini player.
    func presentPlayer(_ item: MediaItem) {
        pendingPlayerItem = item
    }

    func clearNowPlaying() {
        nowPlayingItem = nil
    }

    func rememberNowPlaying(_ item: MediaItem) {
        nowPlayingItem = item
    }

    func updateNowPlayingPosition(_ position: TimeInterval) {
        guard var item = nowPlayingItem, position > 0 else { return }
        UnstartedShows.shared.noteStarted(item)
        item.playbackPosition = position
        nowPlayingItem = item
    }

    var canManageSubtitles: Bool {
        RemoteSubtitleOffer.canManageSubtitles(
            isAdministrator: isAdministrator,
            enableSubtitleManagement: enableSubtitleManagement
        )
    }

    /// Anyone can add a subtitle for their own device.
    func shouldShowAddSubtitles(for item: MediaItem) -> Bool {
        item.supportsRemoteSubtitles && !item.isYouTube
    }

    /// Saving onto the server, for everyone who uses it, still takes the server's permission.
    func canSaveSubtitlesToServer(for item: MediaItem) -> Bool {
        // Evey has no such search. Silo's Jellyfin-compatible API delivers subtitles but has no remote subtitle search.
        guard !isSiloServer, !isEveyServer else { return false }
        return RemoteSubtitleOffer.shouldShowAddSubtitles(
            canManageSubtitles: canManageSubtitles,
            pluginAvailable: openSubtitlesAvailable,
            supportsRemote: item.supportsRemoteSubtitles
        )
    }

    var isDiscoverAvailable: Bool {
        PluginSettings.isSeerrConfigured
    }

    private(set) var tmdbCatalog = JellyfinTmdbCatalog()
    private(set) var currentSSID: String?
    private(set) var activeRoute: HomeNetworkRoute = .remote
    let adaptiveBitrate = AdaptiveBitrateStore()
    private var pathMonitor: NWPathMonitor?
    private var playbackLaunchOptions: [String: PlaybackLaunchOptions] = [:]
    /// Each title's versions once read. A menu's rows never load anything themselves, so the
    /// controls that open them fill this first.
    private(set) var mediaVersions: [String: [MediaVersion]] = [:]
    @ObservationIgnored private var mediaVersionLoads: Set<String> = []
    /// Counts local layout changes, so a server read that started before one doesn't undo it.
    @ObservationIgnored private var displayPreferencesRevision = 0

    private var homeTask: Task<Void, Never>?

    init(
        snapshotStore: any HomeSnapshotStoring = FileHomeSnapshotStore(),
        itemDetailStore: any ItemDetailSnapshotStoring = FileItemDetailSnapshotStore(),
        catalogStore: any CatalogSnapshotStoring = FileCatalogSnapshotStore()
    ) {
        self.snapshotStore = snapshotStore
        self.itemDetailStore = itemDetailStore
        self.catalogStore = catalogStore
    }

    /// In-memory title lists for library rooms, so push/pop does not flash empty and re-index.
    private var libraryRoomCatalogs: [String: [MediaItem]] = [:]
    /// In-memory Movies/Shows catalogs so dock switches keep the grid warm without re-indexing.
    private var memoryCatalogs: [LibraryKind: [MediaItem]] = [:]
    /// Kinds that already finished listing + artwork index this session.
    private var indexedCatalogKinds: Set<LibraryKind> = []

    /// Cached full catalog for a Movies/Shows tab, so the grid paints instantly on a cold launch.
    /// Only what is already in memory; never reads the disk cache.
    func warmCatalog(kind: LibraryKind) -> [MediaItem] {
        memoryCatalogs[kind] ?? []
    }

    func cachedCatalog(kind: LibraryKind) -> [MediaItem]? {
        if let warm = memoryCatalogs[kind], !warm.isEmpty { return warm }
        guard let session else { return nil }
        return catalogStore.load(userID: session.userID, serverURL: session.serverURL, kind: kind)?.items
    }

    /// Persist a freshly fetched catalog for later cold launches.
    func saveCatalog(_ items: [MediaItem], kind: LibraryKind) {
        guard let session, !items.isEmpty else { return }
        memoryCatalogs[kind] = items
        catalogStore.save(
            CatalogSnapshot(
                version: CatalogSnapshot.currentVersion,
                userID: session.userID,
                serverHost: SnapshotCoding.host(from: session.serverURL),
                libraryKind: kind,
                savedAt: Date(),
                items: items
            )
        )
    }

    /// True after this session has finished indexing that Movies/Shows tab once.
    func hasFinishedCatalogIndex(kind: LibraryKind) -> Bool {
        indexedCatalogKinds.contains(kind)
    }

    func markCatalogIndexFinished(kind: LibraryKind) {
        indexedCatalogKinds.insert(kind)
    }

    func rememberedLibraryItems(libraryID: String) -> [MediaItem]? {
        libraryRoomCatalogs[libraryID]
    }

    func rememberLibraryItems(_ items: [MediaItem], libraryID: String) {
        guard !items.isEmpty else { return }
        libraryRoomCatalogs[libraryID] = items
    }

    func launchOptions(for itemID: String) -> PlaybackLaunchOptions {
        playbackLaunchOptions[itemID] ?? PlaybackLaunchOptions()
    }

    func updateLaunchOptions(for itemID: String, _ mutate: (inout PlaybackLaunchOptions) -> Void) {
        var options = launchOptions(for: itemID)
        mutate(&options)
        playbackLaunchOptions[itemID] = options
    }

    func chooseVersion(_ mediaSourceID: String, for itemID: String) {
        updateLaunchOptions(for: itemID) { $0.chooseVersion(mediaSourceID) }
    }

    @discardableResult
    func loadVersions(for itemID: String) async -> [MediaVersion] {
        if let cached = mediaVersions[itemID] { return cached }
        guard let library, !mediaVersionLoads.contains(itemID) else { return [] }
        mediaVersionLoads.insert(itemID)
        defer { mediaVersionLoads.remove(itemID) }
        let versions = await library.mediaVersions(for: itemID)
        if !versions.isEmpty { mediaVersions[itemID] = versions }
        return versions
    }

    /// Wait until Home has finished, then warm each library tab from smallest catalog to
    /// largest. First launch caches the whole library; later launches only fetch newly
    /// added titles.
    private func startPosterPrefetch(for saved: SavedSession) {
        guard let library else { return }
        prefetchTask?.cancel()
        let catalogStore = self.catalogStore
        let knownLibraries = libraries
        prefetchTask = Task(priority: .background) {
            var catalog = knownLibraries
            if catalog.isEmpty {
                catalog = (try? await library.libraries()) ?? []
            }
            guard !catalog.isEmpty, !Task.isCancelled else { return }
            await PosterPrefetcher.run(
                library: library,
                libraries: catalog,
                userID: saved.userID,
                serverURL: saved.serverURL,
                snapshotStore: catalogStore
            )
            guard !Task.isCancelled else { return }
            await refreshTmdbCatalog()
        }
    }

    private(set) var avatarRevision = 0
    private(set) var artworkRevision = 0

    var avatarURL: URL? {
        guard let session else { return nil }
        return avatarURL(for: session)
    }

    func avatarURL(for account: SavedSession) -> URL? {
        if account.accountID == session?.accountID, let link = account.siloLink,
           let avatar = siloProfiles.first(where: { $0.id == link.profileID })?.avatarURL {
            return avatar
        }
        if account.isEveyServer {
            guard account.accountID == session?.accountID else { return nil }
            guard let url = siloProfiles.first(where: { $0.id == account.userID })?.avatarURL else { return nil }
            // A new picture keeps the same address, so the revision keeps the old one from being reused.
            return avatarRevision == 0 ? url : ServerURL.appending([("r", "\(avatarRevision)")], to: url)
        }
        let builder: ArtworkURLBuilder
        if account.isEmbyServer {
            builder = ArtworkURLBuilder(serverURL: account.serverURL, accessToken: account.accessToken)
        } else if let client {
            builder = ArtworkURLBuilder(client: client)
        } else {
            return nil
        }
        let revision = account.accountID == session?.accountID ? avatarRevision : 0
        return builder.userAvatar(
            userID: account.userID,
            tag: account.userImageTag,
            revision: revision
        )
    }

    var isSignedIn: Bool { session != nil && library != nil }

    /// Signed in to a Silo server through its Jellyfin-compatible API, which serves no Jellyfin
    /// administration, SyncPlay, playlists, remote control, or Live TV.
    var isSiloServer: Bool { session?.isSiloServer == true }

    /// Signed in through Silo's own sign-in, so profiles and profile pictures go through Silo.
    var hasSiloLink: Bool { session?.siloLink != nil }

    var currentSiloProfileID: String? { session?.siloLink?.profileID ?? session?.eveyLink?.profileID }

    var isEveyServer: Bool { session?.isEveyServer == true }

    var eveyLibrary: EveyLibraryClient? { library as? EveyLibraryClient }

    /// Signed in to an Emby server through Emby's own API. There is no Jellyfin `client`.
    var isEmbyServer: Bool { session?.isEmbyServer == true }

    /// Neither Silo's Jellyfin-compatible API nor Emby has SyncPlay, Quick Connect, or Jellyfin
    /// plugins (Zelefin's notifications, Intro Skipper, Jellyfin Enhanced).
    var lacksJellyfinOnlyFeatures: Bool { isSiloServer || isEmbyServer || isEveyServer }
    /// Jellyfin has SyncPlay groups; Evey has its own watch-together rooms.
    var supportsWatchTogether: Bool { !isSiloServer && !isEmbyServer }

    /// Evey calls it Watch Together; SyncPlay is Jellyfin's name.
    var watchTogetherName: String {
        isEveyServer ? "Watch Together" : AppLanguage.string("settings.syncplay", default: "SyncPlay")
    }

    /// Silo serves no Live TV; on Emby it shows only when the server has Live TV turned on.
    var hidesLiveTV: Bool { isSiloServer || isEveyServer || (isEmbyServer && !embyLiveTVEnabled) }

    private(set) var embyLiveTVEnabled = false
    /// Emby's Webhooks notifier, which carries this iPhone's lock-screen alerts on Emby.
    private(set) var embyWebhooksAvailable = false

    var jellyfinLibrary: JellyfinLibraryClient? { library as? JellyfinLibraryClient }

    var embyLibrary: EmbyLibraryClient? { library as? EmbyLibraryClient }

    var liveTVLibrary: (any LiveTVServing)? { library as? any LiveTVServing }

    var remoteSessions: (any RemoteSessionServing)? { library as? any RemoteSessionServing }

    var serverAdmin: (any ServerAdministering)? { library as? any ServerAdministering }

    /// The file being watched, so Add Subtitles can prefer a release timed for it.
    func subtitleMatchContext(for item: MediaItem, mediaSourceID: String?) async -> (hash: String?, fileName: String?) {
        var fileName: String?
        // Jellyfin stores each version as its own item, and that item's ID is the media source ID.
        let lookupID = jellyfinLibrary != nil ? (mediaSourceID ?? item.id) : item.id
        if let jellyfinLibrary, let dto = try? await jellyfinLibrary.itemDTO(id: lookupID).dto {
            let source = dto.mediaSources?.first { $0.id == mediaSourceID } ?? dto.mediaSources?.first
            fileName = OpenSubtitlesMatch.fileName(path: source?.path ?? dto.path, name: source?.name)
        } else if let embyLibrary, let dto = try? await embyLibrary.itemDTO(id: item.id) {
            let source = dto.mediaSources?.first { $0.id == mediaSourceID } ?? dto.mediaSources?.first
            fileName = OpenSubtitlesMatch.fileName(path: source?.path ?? dto.path, name: source?.name)
        }
        guard let library,
              let url = try? library.originalFileDownloadURL(for: item.id, mediaSourceID: mediaSourceID)
        else { return (nil, fileName) }
        var headers = PlaybackHTTPHeaders.fields(for: url)
        if let eveyLibrary {
            headers["Authorization"] = "Bearer \(eveyLibrary.api.accessToken)"
        }
        let hash = await OpenSubtitlesMatch.hashOfRemoteFile(url: url, headers: headers)
        return (hash, fileName)
    }

    /// Jellyfin's Open Subtitles plugin, or Emby's own subtitle providers.
    func remoteSubtitleSearcher() -> (any RemoteSubtitleSearching)? {
        if let embyLibrary {
            return EmbySubtitleClient(api: embyLibrary.api, userID: embyLibrary.userID)
        }
        return client.map(OpenSubtitlesClient.init(client:))
    }

    func makePlaybackReporter(for plan: PlaybackPlan) -> (any PlaybackReporting)? {
        guard OfflinePlaybackPolicy.shouldReportToServer(isLocalFile: plan.streamURL.isFileURL) else {
            return nil
        }
        if let embyLibrary {
            return EmbyPlaybackReporter(api: embyLibrary.api, plan: plan)
        }
        if let eveyLibrary {
            return EveyPlaybackReporter(api: eveyLibrary.api, plan: plan)
        }
        if let client {
            return PlaybackReporter(client: client, plan: plan)
        }
        return nil
    }

    var isReviewDemo: Bool { ReviewDemo.isSession(session) }

    var homeNetworkProfile: HomeNetworkProfile {
        guard let id = session?.accountID else { return HomeNetworkProfile() }
        return HomeNetworkStore.profile(for: id)
    }

    var activeServerURL: URL? {
        client?.configuration.url ?? embyLibrary?.api.serverURL ?? eveyLibrary?.api.serverURL ?? session?.serverURL
    }

    var otherAccounts: [SavedSession] {
        accounts.filter { $0.accountID != session?.accountID }
    }

    func restore() async {
        defer { isRestoring = false }
        ZelefinLog.info("App", "Opened Zelefin \(DeviceIdentity.versionAndBuild)")
        removeOrphanedWebhookAlerts()
        guard let box = try? vault.loadBox() else {
            ZelefinLog.info("Session", "No saved account; showing sign-in")
            return
        }
        if box.retiredSiloAccounts > 0 {
            try? vault.persist(box)
            authNotice = "Silo now signs in through its Jellyfin-compatible API. Sign in again."
        }
        guard let saved = box.current else {
            ZelefinLog.info("Session", "No saved account; showing sign-in")
            return
        }
        accounts = box.accounts
        ZelefinLog.info("Requests", PluginSettings.savedSignInSummary(accountID: saved.accountID))
        apply(saved, serverVersion: saved.serverVersion)
        ZelefinLog.info("Session", "Opened the saved \(Self.serverKind(saved)) account at \(saved.serverURL.host ?? "?") without waiting for the server")
        // Opens on the saved account without waiting for the server: an unreachable one held the
        // logo up for minutes, and downloads play without it.
        Task { await refreshSessionCapabilities() }
    }

    func addUserOnCurrentServer(username: String, password: String) async throws {
        guard let current = session else { throw ZelefinError.missingUser }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw ZelefinError.server("Enter a username.")
        }
        guard !password.isEmpty else {
            throw ZelefinError.server("Enter a password.")
        }
        try await connect(
            serverAddress: current.serverURL.absoluteString,
            username: name,
            password: password,
            serverType: current.isEveyServer ? .evey : current.isEmbyServer ? .emby : .jellyfin
        )
        try await openPendingEveyProfile()
    }

    /// Whether this device can show a code that another signed-in user approves. Silo has no Quick Connect, and
    /// Jellyfin and Emby administrators can turn it off.
    func canAddUserWithQuickConnect() async -> Bool {
        guard let current = session, !isSiloServer else { return false }
        if current.isEveyServer { return true }
        if current.isEmbyServer {
            return (try? await EmbyAPI.quickConnectEnabled(at: current.serverURL, deviceID: DeviceIdentity.deviceID())) == true
        }
        guard let client else { return false }
        return (try? await QuickConnectClient.isEnabled(on: client)) == true
    }

    func addUserUsingQuickConnect(presentCode: @escaping @MainActor @Sendable (String) -> Void) async throws {
        guard let current = session else { throw ZelefinError.missingUser }
        try await connectUsingQuickConnect(
            serverAddress: current.serverURL.absoluteString,
            serverType: current.isEveyServer ? .evey : current.isEmbyServer ? .emby : .jellyfin,
            presentCode: presentCode
        )
        try await openPendingEveyProfile()
    }

    private func openPendingEveyProfile() async throws {
        // The profile picker only exists on the sign-in screen, so a signed-in app opens the account's
        // main profile; the others are one tap away in Profile.
        if let pending = pendingEveySignIn {
            let open = pending.profiles.filter { !($0.hasPin ?? false) }
            guard let chosen = open.first(where: { $0.isDefault ?? false }) ?? open.first,
                  let profile = Self.householdProfiles([chosen], serverURL: pending.url).first else {
                pendingEveySignIn = nil
                throw ZelefinError.server("Every profile on that account has a PIN. Sign out to choose one.")
            }
            try await signInEveyProfile(
                profile,
                pin: nil,
                url: pending.url,
                accessToken: pending.accessToken,
                refreshToken: pending.refreshToken,
                accountUserID: pending.accountUserID,
                serverName: pending.serverName,
                replacing: nil
            )
            pendingEveySignIn = nil
        }
    }

    func connect(
        serverAddress: String,
        username: String,
        password: String,
        serverType: SignInServerType = .jellyfin
    ) async throws {
        do {
            try await signIn(serverAddress: serverAddress, username: username, password: password, serverType: serverType)
            ZelefinLog.info("Session", "Signed in to \(session.map(Self.serverKind) ?? "a server") at \(session?.serverURL.host ?? "?")")
        } catch {
            ZelefinLog.error("Session", "Signing in to \(serverAddress) as \(serverType) failed: \(error.localizedDescription)")
            throw error
        }
    }

    private static func serverKind(_ saved: SavedSession) -> String {
        let kind = saved.isEveyServer ? "Evey" : (saved.isEmbyServer ? "Emby" : (saved.isSiloServer ? "Silo" : "Jellyfin"))
        return saved.serverVersion.map { "\(kind) \($0)" } ?? kind
    }

    /// Says what the address really is when it is not the server type chosen, so a mix-up reads as one
    /// ("This is an Evey server") instead of whatever error the wrong API happens to produce.
    func ensureServerType(_ chosen: SignInServerType, at url: URL) async throws {
        if chosen != .evey, await EveyAPI.isEveyServer(at: url) {
            throw ZelefinError.server("This is an Evey server. Choose Evey.")
        }
        guard chosen == .evey else { return }
        if await SiloAccountClient.isSiloAddress(url) {
            throw ZelefinError.server("This is a Silo server. Choose Silo.")
        }
        if await EmbyAPI.isEmbyServer(at: url) {
            throw ZelefinError.server("This is an Emby server. Choose Emby.")
        }
        if (try? await probe.publicInfo(at: url)) != nil {
            throw ZelefinError.server("This is a Jellyfin server. Choose Jellyfin.")
        }
    }

    private func signIn(
        serverAddress: String,
        username: String,
        password: String,
        serverType: SignInServerType
    ) async throws {
        let url = try await probe.resolvedURL(from: serverAddress)
        try await ensureServerType(serverType, at: url)
        if serverType == .emby {
            try await connectEmby(url: url, username: username, password: password)
            return
        }
        if serverType == .evey {
            try await startEveySignIn(url: url, username: username, password: password)
            return
        }
        let isSiloMainAddress = await SiloAccountClient.isSiloAddress(url)
        switch serverType {
        case .silo:
            if isSiloMainAddress {
                try await startSiloSignIn(url: url, username: username, password: password)
                return
            }
            guard await probe.isSiloServer(at: url) else {
                throw ZelefinError.server("This isn't a Silo server. Choose Jellyfin, or check the address.")
            }
        case .jellyfin:
            if isSiloMainAddress {
                throw ZelefinError.server("This is Silo's main address. Choose Silo, or enter Silo's Jellyfin-compatible address.")
            }
            if await EmbyAPI.isEmbyServer(at: url) {
                throw ZelefinError.server("This is an Emby server. Choose Emby.")
            }
        case .emby, .evey:
            break
        }
        let info = try await probe.publicInfo(at: url)
        let isSilo = await probe.isSiloServer(at: url)
        let deviceID = DeviceIdentity.deviceID()
        let jellyfin = JellyfinNetworking.client(url: url, deviceID: deviceID)
        let auth = try await jellyfin.signIn(username: username, password: password)
        try completeSignIn(
            auth,
            serverURL: url,
            info: info,
            isSiloServer: isSilo,
            deviceID: deviceID,
            fallbackName: username,
            client: jellyfin
        )
    }

    private func connectEmby(url: URL, username: String, password: String) async throws {
        let info: EmbyPublicInfo
        do {
            info = try await EmbyAPI.publicInfo(at: url)
        } catch ZelefinError.accessGateway {
            throw ZelefinError.accessGateway
        } catch {
            throw ZelefinError.server("This isn't an Emby server. Choose Jellyfin, or check the address.")
        }
        guard info.isEmby else {
            throw ZelefinError.server("This isn't an Emby server. Choose Jellyfin, or check the address.")
        }
        let deviceID = DeviceIdentity.deviceID()
        let auth = try await EmbyAPI.authenticate(url: url, username: username, password: password, deviceID: deviceID)
        finishEmbySignIn(url: url, info: info, auth: auth, deviceID: deviceID, fallbackName: username)
    }

    private func finishEmbySignIn(
        url: URL,
        info: EmbyPublicInfo,
        auth: EmbyAuthentication,
        deviceID: String,
        fallbackName: String
    ) {
        let saved = SavedSession(
            serverURL: url,
            accessToken: auth.accessToken,
            userID: auth.user.id,
            userName: auth.user.name ?? fallbackName,
            deviceID: deviceID,
            userImageTag: auth.user.primaryImageTag,
            serverVersion: info.version,
            serverName: info.serverName,
            serverKind: .emby
        )
        serverName = info.serverName
        apply(saved, serverVersion: info.version)
        persist(saved)
        beginFirstRunSetupIfNeeded(for: saved)
    }

    /// Silo's own sign-in: the account, its household profiles, and where its Jellyfin-compatible API is.
    private func startSiloSignIn(url: URL, username: String, password: String) async throws {
        let client = SiloAccountClient(baseURL: url)
        try await client.login(username: username, password: password)
        async let collection = client.profiles()
        async let info = client.connectInfo()
        let compatURL = try await info.compatibleURL()
        let profiles = try await collection
        pendingSiloSignIn = SiloPendingSignIn(
            client: client,
            nativeURL: url,
            compatURL: compatURL,
            profiles: profiles.items,
            avatarUploadEnabled: profiles.avatarUploadEnabled,
            addressWarning: SiloAddressCheck.remoteWarning(nativeURL: url, compatURL: compatURL)
        )
    }

    // MARK: Evey

    /// Evey's profiles in the shape the household picker already draws.
    private static func householdProfiles(_ profiles: [EveyProfile], serverURL: URL) -> [SiloProfile] {
        profiles.map { profile in
            // The picture is served by the profile, not at the stored file path (that address is Evey's web app).
            let avatar: URL? = (profile.avatarPath ?? "").isEmpty
                ? nil
                : ServerURL.resolve(base: serverURL, path: "/api/v1/profiles/\(profile.id)/avatar")
            return SiloProfile(
                id: profile.id,
                name: profile.name,
                avatar: nil,
                avatarURL: avatar,
                hasPin: profile.hasPin == true,
                isChild: profile.isKids == true,
                isPrimary: profile.isDefault == true,
                avatarSource: (profile.avatarPath ?? "").isEmpty ? nil : "upload"
            )
        }
    }

    var pendingEveyProfiles: [SiloProfile] {
        guard let pending = pendingEveySignIn else { return [] }
        return Self.householdProfiles(pending.profiles, serverURL: pending.url)
    }

    private func startEveySignIn(url: URL, username: String, password: String) async throws {
        guard await EveyAPI.isEveyServer(at: url) else {
            throw ZelefinError.server("This isn't an Evey server. Choose another server type, or check the address.")
        }
        let auth: EveyAuthResponse
        do {
            auth = try await EveyAPI.login(url: url, username: username, password: password)
        } catch EveyError.unauthorized(let message) {
            throw ZelefinError.server(message ?? "Invalid username or password.")
        }
        try await beginEveyProfilePick(url: url, auth: auth)
    }

    private func beginEveyProfilePick(url: URL, auth: EveyAuthResponse) async throws {
        let user: EveyUser
        if let known = auth.user {
            user = known
        } else {
            user = try await EveyAPI.currentUser(at: url, accessToken: auth.accessToken)
        }
        let profiles = try await EveyAPI.profiles(url: url, accessToken: auth.accessToken, userID: user.id)
        guard !profiles.isEmpty else { throw ZelefinError.server("This Evey account has no profiles.") }
        let status = try? await EveyAPI.setupStatus(at: url)
        pendingEveySignIn = EveyPendingSignIn(
            url: url,
            accessToken: auth.accessToken,
            refreshToken: auth.refreshToken,
            accountUserID: user.id,
            serverName: status?.serverName,
            profiles: profiles
        )
    }

    private func selectEveyProfile(_ profile: SiloProfile, pin: String?) async throws {
        guard let pending = pendingEveySignIn else { throw ZelefinError.missingUser }
        try await signInEveyProfile(
            profile,
            pin: pin,
            url: pending.url,
            accessToken: pending.accessToken,
            refreshToken: pending.refreshToken,
            accountUserID: pending.accountUserID,
            serverName: pending.serverName,
            replacing: nil
        )
        pendingEveySignIn = nil
    }

    private func switchEveyProfile(_ profile: SiloProfile, pin: String?) async throws {
        guard let current = session, let link = current.eveyLink, let api = eveyLibrary?.api else {
            throw ZelefinError.missingUser
        }
        guard profile.id != current.userID else { return }
        try await signInEveyProfile(
            profile,
            pin: pin,
            url: current.serverURL,
            accessToken: api.accessToken,
            refreshToken: api.refreshToken,
            accountUserID: link.accountUserID,
            serverName: current.serverName,
            replacing: current
        )
    }

    private func signInEveyProfile(
        _ profile: SiloProfile,
        pin: String?,
        url: URL,
        accessToken: String,
        refreshToken: String,
        accountUserID: String,
        serverName name: String?,
        replacing previous: SavedSession?
    ) async throws {
        var pinToken: String?
        if profile.hasPin {
            let trimmed = pin?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else { throw ZelefinError.server("Enter this profile's PIN.") }
            pinToken = try await EveyAPI.verifyPIN(url: url, accessToken: accessToken, profileID: profile.id, pin: trimmed)
        }
        let auth: EveyAuthResponse
        do {
            auth = try await EveyAPI.switchProfile(url: url, refreshToken: refreshToken, profileID: profile.id, pinToken: pinToken)
        } catch EveyError.unauthorized(let message) {
            throw ZelefinError.server(message ?? "Evey rejected the sign-in. Sign in again.")
        }
        let saved = SavedSession(
            serverURL: url,
            accessToken: auth.accessToken,
            userID: profile.id,
            userName: profile.name,
            deviceID: DeviceIdentity.deviceID(),
            serverName: name,
            serverKind: .evey,
            eveyLink: EveyLink(
                refreshToken: auth.refreshToken,
                accountUserID: accountUserID,
                profileID: profile.id,
                profileName: profile.name,
                profileHasPin: profile.hasPin
            )
        )
        serverName = name
        apply(saved, serverVersion: nil)
        persist(saved)
        // Every Evey profile is its own saved account, so switching would show first-run setup again each time.
        if let previous, FirstRunSetupStore.hasCompleted(accountID: previous.accountID) {
            FirstRunSetupStore.markCompleted(accountID: saved.accountID)
        }
        beginFirstRunSetupIfNeeded(for: saved)
        guard let previous, previous.accountID != saved.accountID else { return }
        if var box = try? vault.loadBox() {
            _ = box.remove(id: previous.accountID)
            box.upsert(saved)
            try? vault.persist(box)
            accounts = box.accounts
        }
    }

    private func makeEveyLibrary(for saved: SavedSession, url: URL) -> EveyLibraryClient {
        let api = EveyAPI(
            serverURL: url,
            accessToken: saved.accessToken,
            refreshToken: saved.eveyLink?.refreshToken ?? "",
            profileID: saved.userID,
            deviceID: saved.deviceID
        )
        let accountID = saved.accountID
        api.onTokens = { [weak self] access, refresh in
            Task { @MainActor in self?.storeEveyTokens(access: access, refresh: refresh, accountID: accountID) }
        }
        return EveyLibraryClient(api: api, userID: saved.userID)
    }

    private func storeEveyTokens(access: String, refresh: String, accountID: String) {
        guard var saved = session, saved.accountID == accountID, var link = saved.eveyLink else { return }
        saved.accessToken = access
        link.refreshToken = refresh
        saved.eveyLink = link
        session = saved
        persist(saved)
    }

    private func refreshEveyProfiles(for saved: SavedSession) {
        eveyProfileTask?.cancel()
        guard saved.isEveyServer, let link = saved.eveyLink else { return }
        let accountID = saved.accountID
        eveyProfileTask = Task { [weak self] in
            guard let self, let api = self.eveyLibrary?.api,
                  let list = try? await api.decode(EveyProfileList.self, "/api/v1/users/\(link.accountUserID)/profiles"),
                  !Task.isCancelled, self.session?.accountID == accountID else { return }
            self.siloProfiles = Self.householdProfiles(list.profiles ?? [], serverURL: api.serverURL)
        }
    }

    func cancelSiloProfilePick() {
        if pendingEveySignIn != nil {
            pendingEveySignIn = nil
            return
        }
        if let client = pendingSiloSignIn?.client {
            Task { await client.logout() }
        }
        pendingSiloSignIn = nil
    }

    func selectSiloProfile(_ profile: SiloProfile, pin: String?) async throws {
        if pendingEveySignIn != nil {
            try await selectEveyProfile(profile, pin: pin)
            return
        }
        guard let pending = pendingSiloSignIn else { throw ZelefinError.missingUser }
        try await signInSiloProfile(
            profile,
            pin: pin,
            client: pending.client,
            nativeURL: pending.nativeURL,
            compatURL: pending.compatURL,
            replacing: nil
        )
        siloProfiles = pending.profiles
        siloAvatarUploadEnabled = pending.avatarUploadEnabled
        pendingSiloSignIn = nil
    }

    /// Switches the Silo account to another household profile without the password.
    func switchSiloProfile(_ profile: SiloProfile, pin: String?) async throws {
        if session?.isEveyServer == true {
            try await switchEveyProfile(profile, pin: pin)
            return
        }
        guard let current = session, let link = current.siloLink, let client = siloClient else {
            throw ZelefinError.missingUser
        }
        guard profile.id != link.profileID else { return }
        try await signInSiloProfile(
            profile,
            pin: pin,
            client: client,
            nativeURL: link.nativeURL,
            compatURL: current.serverURL,
            replacing: current
        )
    }

    /// Approves a Jellyfin Quick Connect code for the profile through Silo's own API, then
    /// collects it, so the Jellyfin-compatible session belongs to exactly that profile.
    private func signInSiloProfile(
        _ profile: SiloProfile,
        pin: String?,
        client: SiloAccountClient,
        nativeURL: URL,
        compatURL: URL,
        replacing previous: SavedSession?
    ) async throws {
        var profileToken: String?
        if profile.hasPin {
            let trimmed = pin?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else { throw ZelefinError.server("Enter this profile's PIN.") }
            profileToken = try await client.verifyPIN(profileID: profile.id, pin: trimmed)
        }
        let info = try await probe.publicInfo(at: compatURL)
        let deviceID = DeviceIdentity.deviceID()
        let jellyfin = JellyfinNetworking.client(url: compatURL, deviceID: deviceID)
        let handshake = try await QuickConnectClient.start(on: jellyfin)
        try await client.approveHandoff(code: handshake.code, profileID: profile.id, profileToken: profileToken)
        let secret = try await QuickConnectClient.waitUntilAuthorized(
            handshake,
            on: jellyfin,
            pollInterval: .milliseconds(500),
            maximumPolls: 40
        )
        let auth = try await jellyfin.signIn(quickConnectSecret: secret)
        let link = SiloLink(
            nativeURL: nativeURL,
            accessToken: await client.accessToken,
            refreshToken: await client.refreshToken,
            profileID: profile.id,
            profileName: profile.name,
            profileHasPin: profile.hasPin,
            profileToken: profileToken
        )
        // Switching profiles on the same server must not show first-run setup again.
        let skipSetup = previous.map { FirstRunSetupStore.hasCompleted(accountID: $0.accountID) } ?? false
        try completeSignIn(
            auth,
            serverURL: compatURL,
            info: info,
            isSiloServer: true,
            siloLink: link,
            deviceID: deviceID,
            fallbackName: profile.name,
            client: jellyfin
        )
        if skipSetup, let id = session?.accountID {
            FirstRunSetupStore.markCompleted(accountID: id)
            needsFirstRunSetup = false
        }
        guard let previous, previous.accountID != session?.accountID else { return }
        if var box = try? vault.loadBox() {
            _ = box.remove(id: previous.accountID)
            if let session { box.upsert(session) }
            try? vault.persist(box)
            accounts = box.accounts
        }
        let stale = JellyfinNetworking.client(
            url: previous.serverURL,
            accessToken: previous.accessToken,
            deviceID: previous.deviceID
        )
        Task {
            // The old profile's webhook would keep pushing that profile's alerts to this phone.
            await Self.removeWebhookAlerts(for: previous, emby: nil, silo: client)
            try? await stale.signOut()
        }
    }

    func connectReviewDemo() {
        guard ReviewDemo.isEnabled else { return }
        let saved = ReviewDemo.session
        apply(saved)
        persist(saved)
    }

    /// Approves a Quick Connect code from another device for the signed-in account.
    func authorizeQuickConnect(code: String) async throws {
        if let eveyLibrary {
            try await eveyLibrary.api.authorizeQuickConnect(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
            return
        }
        guard !isEmbyServer else {
            throw ZelefinError.server("Quick Connect is a Jellyfin feature.")
        }
        guard let client else {
            throw ZelefinError.server("Sign in to authorize Quick Connect.")
        }
        guard try await QuickConnectClient.isEnabled(on: client) else {
            throw ZelefinError.quickConnectDisabled
        }
        try await QuickConnectClient.authorize(
            code: code,
            on: client,
            userID: session?.userID
        )
    }

    /// Signs in with Quick Connect, calling `presentCode` when the code is ready.
    /// Jellyfin and Emby both issue a code on this device. Silo uses a username and password.
    func connectUsingQuickConnect(
        serverAddress: String,
        serverType: SignInServerType = .jellyfin,
        presentCode: @escaping @MainActor @Sendable (String) -> Void
    ) async throws {
        switch serverType {
        case .jellyfin:
            try await connectJellyfinUsingQuickConnect(serverAddress: serverAddress, presentCode: presentCode)
        case .emby:
            try await connectEmbyUsingQuickConnect(serverAddress: serverAddress, presentCode: presentCode)
        case .silo:
            throw ZelefinError.server("Silo signs in with a username and password.")
        case .evey:
            try await connectEveyUsingQuickConnect(serverAddress: serverAddress, presentCode: presentCode)
        }
    }

    private func connectEveyUsingQuickConnect(
        serverAddress: String,
        presentCode: @escaping @MainActor @Sendable (String) -> Void
    ) async throws {
        let url = try await probe.resolvedURL(from: serverAddress)
        try await ensureServerType(.evey, at: url)
        guard await EveyAPI.isEveyServer(at: url) else {
            throw ZelefinError.server("This isn't an Evey server. Choose another server type, or check the address.")
        }
        let handshake = try await EveyAPI.quickConnectInitiate(at: url)
        // Evey approves the code's last six characters as well, which is what a person can type.
        presentCode(String(handshake.code.suffix(6)).uppercased())
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expiry = handshake.expiresAt.flatMap { formatter.date(from: $0) } ?? Date().addingTimeInterval(300)
        while Date() < expiry {
            try Task.checkCancellation()
            if let auth = try await EveyAPI.quickConnectCheck(at: url, code: handshake.code) {
                try await beginEveyProfilePick(url: url, auth: auth)
                return
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw ZelefinError.quickConnectExpired
    }

    private func connectJellyfinUsingQuickConnect(
        serverAddress: String,
        presentCode: @escaping @MainActor @Sendable (String) -> Void
    ) async throws {
        let url = try await probe.resolvedURL(from: serverAddress)
        try await ensureServerType(.jellyfin, at: url)
        if await SiloAccountClient.isSiloAddress(url) {
            throw ZelefinError.siloNativeAddress
        }
        if await EmbyAPI.isEmbyServer(at: url) {
            throw ZelefinError.server("This is an Emby server. Choose Emby.")
        }
        let info = try await probe.publicInfo(at: url)
        let isSilo = await probe.isSiloServer(at: url)
        let deviceID = DeviceIdentity.deviceID()
        let jellyfin = JellyfinNetworking.client(url: url, deviceID: deviceID)

        guard try await QuickConnectClient.isEnabled(on: jellyfin) else {
            throw ZelefinError.quickConnectDisabled
        }

        let handshake = try await QuickConnectClient.start(on: jellyfin)
        presentCode(handshake.groupedCode)

        let secret = try await QuickConnectClient.waitUntilAuthorized(handshake, on: jellyfin)
        try Task.checkCancellation()

        let auth = try await jellyfin.signIn(quickConnectSecret: secret)
        try completeSignIn(
            auth,
            serverURL: url,
            info: info,
            isSiloServer: isSilo,
            deviceID: deviceID,
            fallbackName: auth.user?.name ?? "User",
            client: jellyfin
        )
    }

    private func connectEmbyUsingQuickConnect(
        serverAddress: String,
        presentCode: @escaping @MainActor @Sendable (String) -> Void
    ) async throws {
        let url = try await probe.resolvedURL(from: serverAddress)
        try await ensureServerType(.emby, at: url)
        let info: EmbyPublicInfo
        do {
            info = try await EmbyAPI.publicInfo(at: url)
        } catch ZelefinError.accessGateway {
            throw ZelefinError.accessGateway
        } catch {
            throw ZelefinError.server("This isn't an Emby server. Choose Jellyfin, or check the address.")
        }
        guard info.isEmby else {
            throw ZelefinError.server("This isn't an Emby server. Choose Jellyfin, or check the address.")
        }
        let deviceID = DeviceIdentity.deviceID()
        guard try await EmbyAPI.quickConnectEnabled(at: url, deviceID: deviceID) else {
            throw ZelefinError.quickConnectDisabled
        }
        let handshake = try await EmbyAPI.startQuickConnect(at: url, deviceID: deviceID)
        presentCode(handshake.groupedCode)
        let secret = try await EmbyAPI.waitForQuickConnect(handshake, at: url, deviceID: deviceID)
        try Task.checkCancellation()
        let auth = try await EmbyAPI.authenticateWithQuickConnect(at: url, secret: secret, deviceID: deviceID)
        finishEmbySignIn(
            url: url,
            info: info,
            auth: auth,
            deviceID: deviceID,
            fallbackName: auth.user.name ?? "User"
        )
    }

    private func completeSignIn(
        _ auth: AuthenticationResult,
        serverURL: URL,
        info: PublicSystemInfo,
        isSiloServer: Bool,
        siloLink: SiloLink? = nil,
        deviceID: String,
        fallbackName: String,
        client jellyfin: JellyfinClient
    ) throws {
        guard let token = auth.accessToken, let user = auth.user, let userID = user.id else {
            throw ZelefinError.missingUser
        }

        let saved = SavedSession(
            serverURL: serverURL,
            accessToken: token,
            userID: userID,
            userName: siloLink?.profileName
                ?? SavedSession.displayName(user.name ?? fallbackName, isSiloServer: isSiloServer),
            deviceID: deviceID,
            userImageTag: user.primaryImageTag,
            serverVersion: info.version,
            serverName: info.serverName,
            isSiloServer: isSiloServer,
            siloLink: siloLink
        )
        serverName = info.serverName
        apply(saved, client: jellyfin, serverVersion: info.version)
        persist(saved)
        beginFirstRunSetupIfNeeded(for: saved)
    }

    func switchTo(_ account: SavedSession) async {
        guard account.accountID != session?.accountID else { return }
        if let current = session {
            persist(current, select: false)
        }
        apply(account, serverVersion: account.serverVersion)
        persist(account)
    }

    func signOut() async {
        ZelefinLog.info("Session", "Signed out")
        homeTask?.cancel()
        let leaving = session
        let silo = siloClient
        let embyClient = embyLibrary
        let remote = client
        let emby = embyLibrary?.api
        let evey = eveyLibrary?.api
        let companion = remote.map(ZelefinCompanionClient.init)
        let remaining: SavedSession?
        if let id = session?.accountID, var box = try? vault.loadBox() {
            AccountSwitchPIN.remove(for: id)
            remaining = box.remove(id: id)
            try? vault.persist(box)
            accounts = box.accounts
        } else {
            remaining = nil
            vault.delete()
            accounts = []
        }
        clearLocalSession()
        CompanionSettings.pluginInstalled = false
        if let remaining {
            apply(remaining, serverVersion: remaining.serverVersion)
            persist(remaining)
        }
        Task {
            // Deleting an Emby or Silo webhook needs the sign-in that the calls below revoke.
            if let leaving {
                await Self.removeWebhookAlerts(for: leaving, emby: embyClient, silo: silo)
            }
            if let evey, let leaving { await removeEveyPush(api: evey, accountID: leaving.accountID) }
            await silo?.logout()
            await companion?.deleteDevice()
            // The plugin keeps one row per device, so that also dropped the account now in use.
            await registerCompanionPushIfNeeded()
            try? await remote?.signOut()
            await emby?.signOut()
            await evey?.signOut()
        }
    }

    /// Sign-outs before this fix left their alerts running. The push service hook needs no sign-in to
    /// drop, so a registration whose account is gone can still be stopped. An unreadable keychain
    /// (before the first unlock after a restart) is not "no accounts", so then nothing is touched.
    private func removeOrphanedWebhookAlerts() {
        let kept: Set<String>
        if let box = try? vault.loadBox() {
            kept = Set(box.accounts.map(\.accountID))
        } else if UIApplication.shared.isProtectedDataAvailable {
            kept = []
        } else {
            return
        }
        let orphaned = Set(EmbyAlertRegistration.savedAccountIDs() + SiloAlertRegistration.savedAccountIDs())
            .subtracting(kept)
        for accountID in orphaned {
            if let registration = EmbyAlertRegistration.saved(for: accountID) {
                EmbyAlertRegistration.save(nil, for: accountID)
                Task { await PushHookRelay.remove(.emby, hookID: registration.hookID) }
            }
            if let registration = SiloAlertRegistration.saved(for: accountID) {
                SiloAlertRegistration.save(nil, for: accountID)
                Task { await PushHookRelay.remove(.silo, hookID: registration.hookID) }
            }
        }
    }

    /// Stops this phone's Emby and Silo alerts for an account leaving it. The push service drops the
    /// hook first, so delivery stops even when the server can't be reached; then the server forgets
    /// the webhook.
    private static func removeWebhookAlerts(
        for account: SavedSession,
        emby: EmbyLibraryClient?,
        silo: SiloAccountClient?
    ) async {
        if let registration = EmbyAlertRegistration.saved(for: account.accountID) {
            EmbyAlertRegistration.save(nil, for: account.accountID)
            await PushHookRelay.remove(.emby, hookID: registration.hookID)
            if let entryID = registration.entryID {
                await emby?.deleteAlertWebhook(entryID: entryID)
            }
        }
        if let registration = SiloAlertRegistration.saved(for: account.accountID) {
            SiloAlertRegistration.save(nil, for: account.accountID)
            await PushHookRelay.remove(.silo, hookID: registration.hookID)
            if let webhookID = registration.webhookID, let link = account.siloLink, let silo {
                await silo.deleteWebhook(id: webhookID, profileID: link.profileID, profileToken: link.profileToken)
            }
        }
    }

    func changePassword(current: String, new: String) async throws {
        let currentPassword = current.trimmingCharacters(in: .whitespacesAndNewlines)
        let newPassword = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !currentPassword.isEmpty, !newPassword.isEmpty else {
            throw ZelefinError.server("Enter your current password and a new password.")
        }
        if let embyLibrary {
            try await embyLibrary.changePassword(current: currentPassword, new: newPassword)
            return
        }
        guard let client, let session else { throw ZelefinError.missingUser }
        _ = try await client.send(
            Paths.updateUserPassword(
                userID: session.userID,
                .init(currentPw: currentPassword, newPw: newPassword)
            )
        )
    }

    func updateProfileImage(_ jpeg: Data) async throws {
        if let link = session?.siloLink, let siloClient {
            guard jpeg.count <= 10 * 1_024 * 1_024 else {
                throw ZelefinError.server("Choose a photo smaller than 10 MB.")
            }
            let updated = try await siloClient.uploadAvatar(
                profileID: link.profileID,
                profileToken: link.profileToken,
                jpeg: jpeg
            )
            replaceSiloProfile(updated)
            avatarRevision += 1
            return
        }
        if session?.isEveyServer == true, let link = session?.eveyLink, let api = eveyLibrary?.api {
            guard !jpeg.isEmpty else { throw ZelefinError.server("Zelefin could not read that photo.") }
            guard jpeg.count <= 10 * 1_024 * 1_024 else {
                throw ZelefinError.server("Choose a photo smaller than 10 MB.")
            }
            try await api.uploadAvatar(profileID: link.profileID, jpeg: jpeg)
            if let list = try? await api.decode(EveyProfileList.self, "/api/v1/users/\(link.accountUserID)/profiles") {
                siloProfiles = Self.householdProfiles(list.profiles ?? [], serverURL: api.serverURL)
            }
            avatarRevision += 1
            return
        }
        guard let userID = session?.userID else { throw ZelefinError.missingUser }
        try await updateProfileImage(userID: userID, jpeg: jpeg)
    }

    func updateProfileImage(userID: String, jpeg: Data) async throws {
        guard !jpeg.isEmpty else {
            throw ZelefinError.server("Zelefin could not read that photo.")
        }
        try ensureCanChangePhoto(of: userID)
        if let embyLibrary {
            try await embyLibrary.uploadUserImage(userID: userID, jpeg: jpeg)
        } else {
            try await postProfileImage(jpeg, userID: userID)
        }
        if userID == session?.userID {
            avatarRevision += 1
            await refreshAccount()
        }
    }

    func removeProfileImage() async throws {
        if let link = session?.siloLink, let siloClient {
            let current = siloProfiles.first(where: { $0.id == link.profileID })
            if current?.hasUploadedAvatar == true {
                try await siloClient.deleteAvatar(profileID: link.profileID, profileToken: link.profileToken)
                await refreshSiloProfiles()
            } else {
                replaceSiloProfile(
                    try await siloClient.setAvatarPreset(profileID: link.profileID, profileToken: link.profileToken, preset: nil)
                )
            }
            avatarRevision += 1
            return
        }
        guard let userID = session?.userID else { throw ZelefinError.missingUser }
        try await removeProfileImage(userID: userID)
    }

    func removeProfileImage(userID: String) async throws {
        try ensureCanChangePhoto(of: userID)
        if let embyLibrary {
            try await embyLibrary.deleteUserImage(userID: userID)
        } else {
            guard let client else { throw ZelefinError.missingUser }
            _ = try await client.send(Paths.deleteUserImage(userID: userID))
        }
        if userID == session?.userID {
            avatarRevision += 1
            await refreshAccount()
        }
    }

    private func ensureCanChangePhoto(of userID: String) throws {
        guard UserImageAdminPolicy.canChangePhoto(
            actorIsAdmin: isAdministrator,
            actorUserID: session?.userID,
            targetUserID: userID
        ) else {
            throw ZelefinError.server("Sign in with an administrator to change another user's photo.")
        }
    }

    func refreshHome() async {
        await loadHome(force: true)
    }

    func markWatched(_ item: MediaItem) async throws {
        guard let library else { throw ZelefinError.missingUser }
        try await library.markPlayed(itemID: item.id)
        UnstartedShows.shared.noteStarted(item)
        removeFromHome(itemID: item.id)
        Task { await refreshHome() }
    }

    func markUnwatched(_ item: MediaItem) async throws {
        guard let library else { throw ZelefinError.missingUser }
        try await library.markUnplayed(itemID: item.id)
        UnstartedShows.shared.noteUnwatched(item)
        Task { await refreshHome() }
    }

    func hideFromRecentlyWatched(_ item: MediaItem) async throws {
        guard let library else { throw ZelefinError.missingUser }
        try await library.markUnplayed(itemID: item.id)
        UnstartedShows.shared.noteUnwatched(item)
        removeFromHome(itemID: item.id)
        Task { await refreshHome() }
    }

    func hideFromHomeQueue(_ item: MediaItem) async throws {
        guard jellyfinEnhancedAvailable, let client else {
            throw ZelefinError.server("Jellyfin Enhanced is not installed on this server.")
        }
        guard let userID = session?.userID else { throw ZelefinError.missingUser }
        let surface = JellyfinEnhancedHomeHide.surface(queueKind: item.queueKind)
        if surface == .continueWatching, !jellyfinEnhancedRemoveContinueWatching {
            throw ZelefinError.server("Remove from Continue Watching is turned off in Jellyfin Enhanced.")
        }
        HomeQueueHideStore.insert(item.id, userID: userID, surface: surface)
        removeFromHome(itemID: item.id)
        do {
            try await JellyfinEnhancedClient(client: client).hideFromHome(itemID: item.id, surface: surface)
        } catch {
            HomeQueueHideStore.remove(item.id, userID: userID)
            Task { await refreshHome() }
            throw error
        }
        Task { await refreshHome() }
    }

    func noteHomeQueueResumed(_ itemID: String) {
        guard let userID = session?.userID else { return }
        HomeQueueHideStore.remove(itemID, userID: userID)
    }

    func toggleFavorite(_ item: MediaItem) async throws -> MediaItem {
        guard let library else { throw ZelefinError.missingUser }
        let next = !item.isFavorite
        let saved = try await library.markFavorite(itemID: item.id, isFavorite: next)
        return item.withFavorite(saved)
    }

    func toggleWatchlist(_ item: MediaItem) async throws -> MediaItem {
        guard let library else { throw ZelefinError.missingUser }
        let next = !item.isWatchlisted
        try await library.setWatchlisted(itemID: item.id, watchlisted: next)
        return item.withWatchlisted(next)
    }

    func setLikes(_ item: MediaItem, likes: Bool?) async throws -> MediaItem {
        guard let library else { throw ZelefinError.missingUser }
        let saved = try await library.setLikes(itemID: item.id, likes: likes)
        return item.withLikes(saved)
    }

    func playOnSession(sessionID: String, item: MediaItem) async throws {
        guard let library else { throw ZelefinError.missingUser }
        try await library.playOnSession(
            sessionID: sessionID,
            itemIDs: [item.id],
            startPosition: item.playbackPosition > 5 ? item.playbackPosition : nil
        )
    }

    func pullDisplayPreferences() async {
        guard let library, !isReviewDemo else { return }
        let revision = displayPreferencesRevision
        guard let prefs = try? await library.displayPreferenceCustomPrefs() else { return }
        // A change made here while the server answered is newer than the server's copy. Applying
        // it put a library dragged in Interface back where it was.
        guard revision == displayPreferencesRevision else { return }
        DisplayPreferencesSync.apply(prefs)
    }

    func pushDisplayPreferences() async {
        guard let library, !isReviewDemo else { return }
        displayPreferencesRevision += 1
        try? await library.updateDisplayPreferenceCustomPrefs(DisplayPreferencesSync.customPrefs())
    }

    func noteSyncPlayJoined(groupID: String?, name: String?) {
        syncPlayGroupID = groupID
        if let name, !name.isEmpty {
            syncPlayGroupName = name
        }
        let label = syncPlayGroupName ?? watchTogetherName
        SyncPlayActivityPresenter.start(groupName: label, statusLine: "Joined", service: watchTogetherName)
    }

    func noteSyncPlayLeft() {
        syncPlayGroupID = nil
        syncPlayGroupName = nil
        syncPlayPlaylistItemID = nil
        SyncPlayActivityPresenter.stop()
    }

    func noteSyncPlayPlaylistItem(_ playlistItemID: String?) {
        syncPlayPlaylistItemID = playlistItemID
    }

    func createSyncPlayGroup(name: String) async throws {
        guard let library else { throw ZelefinError.missingUser }
        let group = try await library.syncPlayCreateGroup(name: name)
        syncPlayGroupID = group.id
        syncPlayGroupName = group.name
        SyncPlayActivityPresenter.start(groupName: group.name, statusLine: "Joined")
    }

    func joinSyncPlayGroup(_ group: SyncPlayGroupInfo) async throws {
        guard let library else { throw ZelefinError.missingUser }
        try await library.syncPlayJoinGroup(id: group.id)
        syncPlayGroupID = group.id
        syncPlayGroupName = group.name
        SyncPlayActivityPresenter.start(groupName: group.name, statusLine: "Joined")
    }

    func leaveSyncPlayGroup() async throws {
        try await library?.syncPlayLeaveGroup()
        noteSyncPlayLeft()
    }

    /// Joins an Evey room by its code and opens what it is watching.
    func joinWatchRoom(code: String) async throws {
        guard let library = library as? EveyLibraryClient else { throw ZelefinError.missingUser }
        let room = try await library.watchRoom.join(code: code)
        noteSyncPlayJoined(groupID: room.roomID, name: EveyWatchRoom.name(code: code.uppercased()))
        pendingPlayerItem = try await library.item(id: room.mediaID)
    }

    /// Regular Play while already in a group should queue the title for everyone.
    @discardableResult
    func playIfSyncPlay(_ item: MediaItem) -> Bool {
        guard syncPlayGroupID != nil, !lacksJellyfinOnlyFeatures else { return false }
        Task { try? await playInSyncPlay(item) }
        return true
    }

    func playInSyncPlay(_ item: MediaItem, createGroupNamed name: String? = nil) async throws {
        if let name, syncPlayGroupID == nil {
            try await createSyncPlayGroup(name: name)
        }
        guard syncPlayGroupID != nil, let library else {
            throw ZelefinError.server(isEveyServer ? "Join or create a room first." : "Join or create a SyncPlay group first.")
        }
        try await library.syncPlaySetQueue(
            itemIDs: [item.id],
            startPosition: item.playbackPosition > 5 ? item.playbackPosition : 0
        )
        pendingPlayerItem = item
    }

    func forwardSyncPlay(_ action: RemotePlaybackAction) async {
        guard syncPlayGroupID != nil, let library else { return }
        do {
            switch action {
            case .pause:
                try await library.syncPlayPause()
            case .play, .playPause:
                try await library.syncPlayUnpause()
            case .seek(let time):
                try await library.syncPlaySeek(to: time)
                try? await library.syncPlayReady(
                    isPlaying: true,
                    playlistItemID: syncPlayPlaylistItemID,
                    position: time
                )
            case .stop:
                try await library.syncPlayStop()
            default:
                break
            }
        } catch {
            // Keep local playback going if the group command fails.
        }
    }

    func presentSyncPlayItem(id: String, start: TimeInterval? = nil) async {
        guard let loaded = try? await library?.item(id: id) else { return }
        var item = loaded
        if let start {
            item.playbackPosition = start
        }
        if pendingPlayerItem?.id != item.id {
            pendingPlayerItem = item
        } else if let start {
            var current = pendingPlayerItem
            current?.playbackPosition = start
            pendingPlayerItem = current
        }
    }

    private func removeFromHome(itemID: String) {
        homeLayout = HomeLayoutPreferences.removing(itemID, from: homeLayout)
        persistSnapshot()
    }

    private func refreshAccount() async {
        guard !ReviewDemo.isSession(session) else { return }
        if let embyLibrary {
            guard let user = try? await embyLibrary.currentUser(), var saved = session, saved.isEmbyServer else { return }
            if let name = user.name { saved.userName = name }
            saved.userImageTag = user.primaryImageTag
            session = saved
            persist(saved)
            return
        }
        guard let client else { return }
        guard let user = try? await client.send(Paths.getCurrentUser).value else { return }
        guard var saved = session else { return }
        if let link = saved.siloLink {
            saved.userName = link.profileName
        } else if let name = user.name {
            saved.userName = SavedSession.displayName(name, isSiloServer: saved.isSiloServer)
        }
        saved.userImageTag = user.primaryImageTag
        session = saved
        persist(saved)
    }

    private func persist(_ session: SavedSession, select: Bool = true) {
        try? vault.save(session, select: select)
        accounts = (try? vault.loadBox())?.accounts ?? [session]
    }

    private func clearLocalSession() {
        prefetchTask?.cancel()
        prefetchTask = nil
        RemoteControlHub.shared.disconnect()
        incomingSessionMessage = nil
        session = nil
        client = nil
        library = nil
        siloClient = nil
        siloProfiles = []
        siloAvatarUploadEnabled = false
        pendingSiloSignIn = nil
        pendingEveySignIn = nil
        eveyProfileTask?.cancel()
        serverName = nil
        homeLayout = HomeLayout(featured: [], sections: [])
        libraries = []
        homeError = nil
        isLoadingHome = false
        introSkipperPresence = .notInstalled
        theIntroDBPresence = .notInstalled
        openSubtitlesAvailable = false
        jellyfinEnhancedAvailable = false
        jellyfinEnhancedRemoveContinueWatching = false
        companionAvailable = false
        isAdministrator = false
        embyLiveTVEnabled = false
        embyWebhooksAvailable = false
        enableSubtitleManagement = false
        syncPlayGroupID = nil
        syncPlayGroupName = nil
        syncPlayPlaylistItemID = nil
        pendingPlayerItem = nil
        nowPlayingItem = nil
        SyncPlayActivityPresenter.stop()
        CatalogIndexLiveActivity.finishIfNeeded()
        RemoteSessionsLiveActivityMonitor.stop()
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        ZelefinLiveActivityController.shared.stopKind(.request)
        ZelefinLiveActivityController.shared.stopKind(.download)
        ZelefinLiveActivityController.shared.stopKind(.catalog)
        ZelefinLiveActivityController.shared.stopKind(.syncPlay)
        ZelefinLiveActivityController.shared.stopKind(.remoteSession)
        #endif
        needsFirstRunSetup = false
        tmdbCatalog = JellyfinTmdbCatalog()
        itemDetailMemory = [:]
        libraryRoomCatalogs = [:]
        memoryCatalogs = [:]
        indexedCatalogKinds = []
        libraryPage = LibraryPageCache()
        playbackLaunchOptions = [:]
        mediaVersions = [:]
        currentSSID = nil
        activeRoute = .remote
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    private func postProfileImage(_ jpeg: Data, userID: String) async throws {
        guard let session, let client else { throw ZelefinError.missingUser }
        guard var url = ServerURL.resolve(base: client.configuration.url, path: "/UserImage") else {
            throw ZelefinError.invalidServerURL
        }
        url = ServerURL.appending([("userId", userID)], to: url)
        let body = JellyfinImagePayload.requestBody(imageJPEG: jpeg)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("\(body.count)", forHTTPHeaderField: "Content-Length")
        request.setValue(session.accessToken, forHTTPHeaderField: "X-Emby-Token")
        request.setValue(
            "MediaBrowser Client=\"\(DeviceIdentity.clientName)\", Device=\"\(DeviceIdentity.deviceName)\", DeviceId=\"\(session.deviceID)\", Version=\"\(DeviceIdentity.version)\", Token=\"\(session.accessToken)\"",
            forHTTPHeaderField: "Authorization"
        )
        let (data, response) = try await JellyfinNetworking.apiData(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ZelefinError.server("The server did not accept the photo.")
        }
        if AccessGateway.isChallenge(response: http, data: data) {
            throw ZelefinError.accessGateway
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw Self.profileImageFailure(statusCode: http.statusCode, data: data)
        }
    }

    private static func profileImageFailure(statusCode: Int, data: Data) -> ZelefinError {
        let detail = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let detail, !detail.isEmpty, !detail.hasPrefix("<") {
            return .server("The server did not accept the photo. \(detail)")
        }
        return .server("The server did not accept the photo. (\(statusCode))")
    }

    private func apply(
        _ saved: SavedSession,
        client existing: JellyfinClient? = nil,
        serverVersion: String? = nil
    ) {
        let previousAccountID = session?.accountID
        if PluginSettings.shouldClearSession(switchingFrom: previousAccountID, to: saved.accountID) {
            PluginSettings.clearSeerrSession(reason: "a different media server account or address was opened")
        } else if PluginSettings.hasRequestSession, PluginSettings.seerrOwnerAccountID == nil {
            PluginSettings.seerrOwnerAccountID = saved.accountID
        }
        // Landing in a working session clears any stale "session expired" notice.
        authNotice = nil
        session = saved
        restoreNowPlaying()
        if ReviewDemo.isSession(saved) {
            applyReviewDemo(saved)
            return
        }
        applySiloLink(saved)
        refreshEveyProfiles(for: saved)
        startHomeNetworkMonitor()
        let endpoint = homeNetworkEndpoint(for: saved)
        activeRoute = endpoint.route
        let jellyfin: JellyfinClient?
        if saved.isEveyServer {
            jellyfin = nil
            library = makeEveyLibrary(for: saved, url: endpoint.url)
        } else if saved.isEmbyServer {
            jellyfin = nil
            library = Self.makeEmbyLibrary(for: saved, url: endpoint.url)
        } else if let existing,
                  HomeNetworkResolver.isSameEndpoint(existing.configuration.url, endpoint.url),
                  existing.accessToken == saved.accessToken {
            // Same signed-in session / token — keep the live client.
            jellyfin = existing
        } else {
            // New account or token: never reuse another user's client (avatar URLs include api_key).
            jellyfin = JellyfinNetworking.client(
                url: endpoint.url,
                accessToken: saved.accessToken,
                deviceID: saved.deviceID
            )
        }
        client = jellyfin
        if let jellyfin {
            library = JellyfinLibraryClient(client: jellyfin, userID: saved.userID, serverVersion: serverVersion ?? saved.serverVersion)
        }
        if previousAccountID != saved.accountID {
            avatarRevision += 1
        }
        serverName = saved.serverName ?? saved.serverURL.host
        introSkipperPresence = .notInstalled
        theIntroDBPresence = .notInstalled
        openSubtitlesAvailable = false
        jellyfinEnhancedAvailable = false
        jellyfinEnhancedRemoveContinueWatching = false
        companionAvailable = false
        isAdministrator = false
        embyLiveTVEnabled = false
        embyWebhooksAvailable = false
        enableSubtitleManagement = false
        itemDetailMemory = [:]
        libraryRoomCatalogs = [:]
        memoryCatalogs = [:]
        indexedCatalogKinds = []
        libraryPage = LibraryPageCache()
        playbackLaunchOptions = [:]
        mediaVersions = [:]
        restoreSnapshot(for: saved)
        Task { await refreshAccount() }
        Task { await refreshSessionCapabilities() }
        Task { await pullDisplayPreferences() }
        Task { await loadHome(force: true) }
        Task { await refreshHomeNetworkSSID() }
        if let jellyfin {
            RemoteControlHub.shared.connect(client: jellyfin, session: saved)
        } else if let embyLibrary {
            RemoteControlHub.shared.connect(emby: embyLibrary.api)
        }
        Task { await refreshServerCapabilities(at: endpoint.url) }
    }

    private static func makeEmbyLibrary(for saved: SavedSession, url: URL) -> EmbyLibraryClient {
        EmbyLibraryClient(
            api: EmbyAPI(serverURL: url, accessToken: saved.accessToken, deviceID: saved.deviceID),
            userID: saved.userID
        )
    }

    private func applySiloLink(_ saved: SavedSession) {
        guard let link = saved.siloLink else {
            siloClient = nil
            siloProfiles = []
            siloAvatarUploadEnabled = false
            return
        }
        let client = SiloAccountClient(
            baseURL: link.nativeURL,
            accessToken: link.accessToken,
            refreshToken: link.refreshToken
        )
        siloClient = client
        let accountID = saved.accountID
        Task {
            await client.setTokenHandler { [weak self] access, refresh in
                Task { @MainActor in
                    self?.storeSiloTokens(access: access, refresh: refresh, accountID: accountID)
                }
            }
            await refreshSiloProfiles()
        }
    }

    private func storeSiloTokens(access: String, refresh: String, accountID: String) {
        guard var saved = session, saved.accountID == accountID, var link = saved.siloLink else { return }
        link.accessToken = access
        link.refreshToken = refresh
        saved.siloLink = link
        session = saved
        persist(saved)
    }

    /// Picks one of Silo's preset avatars (DiceBear styles) for the current profile.
    func updateSiloAvatarPreset(_ presetID: String) async throws {
        guard let link = session?.siloLink, let siloClient else { throw ZelefinError.missingUser }
        replaceSiloProfile(
            try await siloClient.setAvatarPreset(
                profileID: link.profileID,
                profileToken: link.profileToken,
                preset: SiloProfileAvatars.presetRef(presetID)
            )
        )
        avatarRevision += 1
    }

    private func replaceSiloProfile(_ updated: SiloProfile) {
        if let index = siloProfiles.firstIndex(where: { $0.id == updated.id }) {
            siloProfiles[index] = updated
        } else {
            siloProfiles.append(updated)
        }
    }

    func refreshSiloProfiles() async {
        guard let siloClient, let collection = try? await siloClient.profiles() else { return }
        siloProfiles = collection.items
        siloAvatarUploadEnabled = collection.avatarUploadEnabled
    }

    private func applyReviewDemo(_ saved: SavedSession) {
        let jellyfin = JellyfinNetworking.client(
            url: saved.serverURL,
            accessToken: saved.accessToken,
            deviceID: saved.deviceID
        )
        client = jellyfin
        library = ReviewDemo.libraryClient(deviceID: saved.deviceID)
        serverName = saved.serverName
        introSkipperPresence = .notInstalled
        theIntroDBPresence = .notInstalled
        openSubtitlesAvailable = false
        jellyfinEnhancedAvailable = false
        jellyfinEnhancedRemoveContinueWatching = false
        companionAvailable = false
        isAdministrator = false
        embyLiveTVEnabled = false
        embyWebhooksAvailable = false
        enableSubtitleManagement = false
        itemDetailMemory = [:]
        libraryRoomCatalogs = [:]
        memoryCatalogs = [:]
        indexedCatalogKinds = []
        libraryPage = LibraryPageCache()
        playbackLaunchOptions = [:]
        mediaVersions = [:]
        libraries = ReviewDemoCatalog.libraries
        homeLayout = HomeLayout(
            featured: ReviewDemoCatalog.featured,
            sections: HomeLayoutPreferences.assemble(
                resume: ReviewDemoCatalog.continueWatching,
                nextUp: ReviewDemoCatalog.nextUp,
                merge: HomeLayoutPreferences.mergeContinueAndNextUp,
                libraries: [ReviewDemoCatalog.recentlyAddedMovies, ReviewDemoCatalog.recentlyAddedShows],
                collections: ReviewDemoCatalog.collectionsSection,
                genres: ReviewDemoCatalog.genresSection,
                recentlyWatched: ReviewDemoCatalog.recentlyWatched
            )
        )
        homeError = nil
        isLoadingHome = false
        Task { await loadHome(force: true) }
    }

    func saveHomeNetwork(_ profile: HomeNetworkProfile) {
        guard let id = session?.accountID else { return }
        HomeNetworkStore.save(profile, for: id)
        applyHomeNetworkEndpoint()
    }

    func requestHomeNetworkAccess() async {
        await WiFiSSID.requestAccess()
        await refreshHomeNetworkSSID()
    }

    private func startHomeNetworkMonitor() {
        guard pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in
                await self?.refreshHomeNetworkSSID()
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.zelefin.home-network"))
        pathMonitor = monitor
    }

    private func refreshHomeNetworkSSID() async {
        currentSSID = await WiFiSSID.current()
        applyHomeNetworkEndpoint()
    }

    private func applyHomeNetworkEndpoint() {
        guard let saved = session, !ReviewDemo.isSession(saved) else { return }
        let endpoint = homeNetworkEndpoint(for: saved)
        activeRoute = endpoint.route
        if saved.isEveyServer {
            // Evey has no Jellyfin client or socket; just rebuild its library for the active route.
            library = makeEveyLibrary(for: saved, url: endpoint.url)
            return
        }
        if saved.isEmbyServer {
            if let embyLibrary, HomeNetworkResolver.isSameEndpoint(embyLibrary.api.serverURL, endpoint.url) {
                return
            }
            let emby = Self.makeEmbyLibrary(for: saved, url: endpoint.url)
            library = emby
            RemoteControlHub.shared.connect(emby: emby.api)
            return
        }
        if let client, HomeNetworkResolver.isSameEndpoint(client.configuration.url, endpoint.url) {
            return
        }
        let jellyfin = JellyfinNetworking.client(
            url: endpoint.url,
            accessToken: saved.accessToken,
            deviceID: saved.deviceID
        )
        client = jellyfin
        library = JellyfinLibraryClient(client: jellyfin, userID: saved.userID, serverVersion: saved.serverVersion)
        RemoteControlHub.shared.connect(client: jellyfin, session: saved)
    }

    private func homeNetworkEndpoint(for saved: SavedSession) -> (url: URL, route: HomeNetworkRoute) {
        let profile = HomeNetworkStore.profile(for: saved.accountID)
        let route = HomeNetworkResolver.route(
            autoSwitch: profile.autoSwitch,
            hasLocalURL: profile.localURL != nil,
            homeSSIDs: profile.homeSSIDs,
            currentSSID: currentSSID,
            ssidReadable: HomeNetworkCapabilities.canMatchSSID
        )
        return (
            HomeNetworkResolver.activeURL(remote: saved.serverURL, local: profile.localURL, route: route),
            route
        )
    }

    private func refreshServerCapabilities(at url: URL) async {
        // Evey answers its web page, not an error, on every route it doesn't have, so a Jellyfin probe reads as a gateway challenge.
        if isEveyServer {
            if let status = try? await EveyAPI.setupStatus(at: url), let name = status.serverName {
                serverName = name
            }
            return
        }
        if isEmbyServer {
            guard let info = try? await EmbyAPI.publicInfo(at: url), var saved = session, saved.isEmbyServer else { return }
            serverName = info.serverName ?? serverName
            saved.serverVersion = info.version ?? saved.serverVersion
            saved.serverName = info.serverName ?? saved.serverName
            session = saved
            persist(saved)
            return
        }
        guard let info = try? await probe.publicInfo(at: url) else { return }
        let isSilo = await probe.isSiloServer(at: url)
        serverName = info.serverName
        library?.updateServerVersion(info.version)
        guard var saved = session else { return }
        let flavorChanged = saved.isSiloServer != isSilo
        saved.serverVersion = info.version
        saved.serverName = info.serverName
        saved.isSiloServer = isSilo
        session = saved
        persist(saved)
        if flavorChanged {
            await refreshSessionCapabilities()
        }
    }

    func beginFirstRunSetupIfNeeded(for saved: SavedSession) {
        guard !ReviewDemo.isSession(saved) else {
            needsFirstRunSetup = false
            return
        }
        needsFirstRunSetup = !FirstRunSetupStore.hasCompleted(accountID: saved.accountID)
    }

    /// Opens setup again from Settings. It stays marked as done, so leaving early is fine.
    func openSetupAgain() {
        guard isSignedIn else { return }
        needsFirstRunSetup = true
    }

    func completeFirstRunSetup() {
        if let id = session?.accountID {
            FirstRunSetupStore.markCompleted(accountID: id)
        }
        needsFirstRunSetup = false
    }

    func applyPlaybackLanguages(audioCode: String, subtitleCode: String) async {
        PlaybackPreferences.audioLanguageCode = audioCode
        PlaybackPreferences.subtitleLanguageCode = subtitleCode
        let audio = audioCode == PlaybackLanguage.automaticCode ? "" : ServerLanguageCode.toServer(audioCode)
        let subtitle = (subtitleCode == PlaybackLanguage.automaticCode || subtitleCode == PlaybackLanguage.offCode)
            ? ""
            : ServerLanguageCode.toServer(subtitleCode)
        let mode: SubtitlePlaybackMode = subtitleCode == PlaybackLanguage.offCode
            ? .none
            : subtitle.isEmpty ? .default : .smart
        if let eveyLibrary {
            var preferences = JellyfinPlaybackPreferences()
            preferences.audioLanguage = ServerLanguageCode.fromServer(audio)
            preferences.playDefaultAudioTrack = audio.isEmpty
            preferences.subtitleLanguage = ServerLanguageCode.fromServer(subtitle)
            preferences.subtitleMode = mode
            try? await eveyLibrary.savePlaybackPreferences(preferences)
            return
        }
        if let embyLibrary {
            var preferences = JellyfinPlaybackPreferences()
            preferences.audioLanguage = ServerLanguageCode.fromServer(audio)
            preferences.playDefaultAudioTrack = audio.isEmpty
            preferences.subtitleLanguage = ServerLanguageCode.fromServer(subtitle)
            preferences.subtitleMode = mode
            try? await embyLibrary.updatePlaybackPreferences(preferences)
            return
        }
        guard let client, let userID = session?.userID else { return }
        var config = (try? await client.send(Paths.getCurrentUser).value.configuration) ?? UserConfiguration()
        config.audioLanguagePreference = audio
        config.isPlayDefaultAudioTrack = audio.isEmpty
        config.subtitleLanguagePreference = subtitle
        config.subtitleMode = mode
        _ = try? await client.send(Paths.updateUserConfiguration(userID: userID, config))
    }

    func jellyfinPlaybackPreferences() async throws -> JellyfinPlaybackPreferences {
        if let eveyLibrary {
            return try await eveyLibrary.playbackPreferences()
        }
        if let embyLibrary {
            return JellyfinPlaybackPreferences(configuration: try await embyLibrary.userConfiguration())
        }
        guard let client else {
            throw ZelefinError.server("Sign in to a Jellyfin server to change these settings.")
        }
        let config = try await client.send(Paths.getCurrentUser).value.configuration ?? UserConfiguration()
        return JellyfinPlaybackPreferences(configuration: config)
    }

    /// Jellyfin picks the starting streams from these, so the device-side language picks
    /// step aside; otherwise an older local pick would override what the user just chose.
    func saveJellyfinPlaybackPreferences(_ preferences: JellyfinPlaybackPreferences) async throws {
        if let eveyLibrary {
            try await eveyLibrary.savePlaybackPreferences(preferences)
            PlaybackPreferences.audioLanguageCode = PlaybackLanguage.automaticCode
            PlaybackPreferences.subtitleLanguageCode = PlaybackLanguage.automaticCode
            return
        }
        if let embyLibrary {
            try await embyLibrary.updatePlaybackPreferences(preferences)
            PlaybackPreferences.audioLanguageCode = PlaybackLanguage.automaticCode
            PlaybackPreferences.subtitleLanguageCode = PlaybackLanguage.automaticCode
            return
        }
        guard let client, let userID = session?.userID else {
            throw ZelefinError.server("Sign in to a Jellyfin server to change these settings.")
        }
        let current = try await client.send(Paths.getCurrentUser).value.configuration ?? UserConfiguration()
        _ = try await client.send(Paths.updateUserConfiguration(userID: userID, preferences.applying(to: current)))
        PlaybackPreferences.audioLanguageCode = PlaybackLanguage.automaticCode
        PlaybackPreferences.subtitleLanguageCode = PlaybackLanguage.automaticCode
    }

    func installZelefinPlugin() async throws {
        guard isAdministrator, let client, !isSiloServer else {
            throw ZelefinError.server("Sign in as a Jellyfin administrator to install the Zelefin plugin.")
        }
        try await ZelefinPluginInstaller(client: client).install()
        await detectPlugins()
    }

    /// The Seerr address saved in the server's Zelefin plugin, if there is one.
    func companionSeerrURL() async -> String? {
        guard let client else { return nil }
        let url = await ZelefinCompanionClient(client: client).config()?.seerrUrl
        return url?.isEmpty == false ? url : nil
    }

    func restartJellyfinAfterPluginInstall() async throws {
        guard isAdministrator, let client, !isSiloServer else {
            throw ZelefinError.server("Sign in as a Jellyfin administrator to restart this server.")
        }
        try await ZelefinPluginInstaller(client: client).restartServer()
    }

    func detectPlugins() async {
        guard let client else {
            introSkipperPresence = .notInstalled
            theIntroDBPresence = .notInstalled
            if let embyLibrary {
                // Emby lists its plugins to administrators only, so other users fall back to their subtitle rights.
                let names = isAdministrator ? await embyLibrary.pluginNames() : []
                openSubtitlesAvailable = RemoteSubtitleOffer.pluginAvailable(
                    listed: OpenSubtitlesPlugin.isInstalled(names: names),
                    catalogNames: names,
                    canManageSubtitles: canManageSubtitles,
                    canListPlugins: isAdministrator
                )
            } else {
                openSubtitlesAvailable = false
            }
            jellyfinEnhancedAvailable = false
            jellyfinEnhancedRemoveContinueWatching = false
            companionAvailable = false
            CompanionSettings.pluginInstalled = false
            return
        }
        let entries = await JellyfinPluginCatalog.entries(client: client)
        let names = entries.filter(\.isEnabled).map(\.name)
        async let introReachable = JellyfinPluginProbe.isReachable(client: client, paths: IntroSkipperPlugin.presenceProbePaths)
        async let theIntroDBReachable = JellyfinPluginProbe.isReachable(client: client, paths: TheIntroDBPlugin.presenceProbePaths)
        introSkipperPresence = .resolving(
            from: entries,
            matches: { IntroSkipperPlugin.isInstalled(names: [$0]) },
            reachable: await introReachable
        )
        theIntroDBPresence = .resolving(
            from: entries,
            matches: { TheIntroDBPlugin.isInstalled(names: [$0]) },
            reachable: await theIntroDBReachable
        )
        openSubtitlesAvailable = RemoteSubtitleOffer.pluginAvailable(
            listed: OpenSubtitlesPlugin.isInstalled(names: names),
            catalogNames: names,
            canManageSubtitles: canManageSubtitles,
            canListPlugins: isAdministrator
        )
        if JellyfinEnhancedPlugin.isInstalled(names: names) {
            jellyfinEnhancedAvailable = true
        } else {
            jellyfinEnhancedAvailable = await JellyfinEnhancedClient(client: client).isReachable()
        }
        if jellyfinEnhancedAvailable {
            jellyfinEnhancedRemoveContinueWatching = await JellyfinEnhancedClient(client: client)
                .removeContinueWatchingEnabled()
        } else {
            jellyfinEnhancedRemoveContinueWatching = false
        }
        var companion = ZelefinCompanionPlugin.isInstalled(names: names)
        if !companion {
            companion = await ZelefinCompanionClient(client: client).config() != nil
        }
        companionAvailable = companion
        CompanionSettings.pluginInstalled = companionAvailable
        if companionAvailable {
            await registerCompanionPush()
        }
    }

    func registerPushToken(_ token: String) async {
        if isEveyServer {
            await syncEveyPush(tokenArrived: true)
            return
        }
        if isEmbyServer {
            await refreshEmbyAlertToken(token)
            return
        }
        if isSiloServer {
            await refreshSiloAlertToken(token)
            return
        }
        guard companionAvailable, LibraryAlertSettings.isEnabled, let client else { return }
        await ZelefinCompanionClient(client: client).registerDevice(token: token)
    }

    // MARK: Silo alerts

    var siloAlertRegistration: SiloAlertRegistration? {
        session.flatMap { SiloAlertRegistration.saved(for: $0.accountID) }
    }

    /// Webhooks live on the profile in Silo's own API, which needs the Silo account sign-in.
    func siloPersonalWebhooksAvailable() async -> Bool {
        guard let link = session?.siloLink, let siloClient else { return false }
        return await siloClient.personalWebhooksAvailable(profileID: link.profileID, profileToken: link.profileToken)
    }

    /// Registers this iPhone with the push service, adds a webhook to the active Silo profile, and
    /// hands the push service that webhook's signing secret so it can check each delivery.
    func enableSiloAlerts(categoryIDs: Set<String>) async throws {
        guard let current = session, let link = current.siloLink, let siloClient else {
            throw ZelefinError.server("Sign in with your Silo account to get notifications from this server.")
        }
        guard let token = PushNotificationCenter.storedToken else { throw EmbyAlertError.noPushToken }
        let accountID = current.accountID
        let flags = SiloAlertCategory.flags(for: categoryIDs)
        let chosen = SiloAlertCategory.all.map(\.id).filter(categoryIDs.contains)
        if var registration = SiloAlertRegistration.saved(for: accountID), let webhookID = registration.webhookID {
            try await siloClient.updateWebhook(id: webhookID, profileID: link.profileID, profileToken: link.profileToken, flags: flags)
            try await siloClient.allowNotificationReasons(flags, profileID: link.profileID, profileToken: link.profileToken)
            if registration.token != token, await PushHookRelay.update(.silo, hookID: registration.hookID, token: token) {
                registration.token = token
            }
            registration.categoryIDs = chosen
            SiloAlertRegistration.save(registration, for: accountID)
            return
        }
        let hook = try await PushHookRelay.register(.silo, token: token, label: current.serverName ?? "Silo")
        do {
            let webhook = try await siloClient.createWebhook(
                profileID: link.profileID,
                profileToken: link.profileToken,
                name: "Zelefin · \(DeviceIdentity.deviceName)",
                url: hook.url,
                flags: flags
            )
            SiloAlertRegistration.save(
                SiloAlertRegistration(hookID: hook.hookId, token: token, webhookID: webhook.id, categoryIDs: chosen),
                for: accountID
            )
            guard await PushHookRelay.update(.silo, hookID: hook.hookId, token: token, signingSecret: webhook.signingSecret) else {
                throw EmbyAlertError.relay("Zelefin's push service could not save this iPhone. Try again in a moment.")
            }
            try await siloClient.allowNotificationReasons(flags, profileID: link.profileID, profileToken: link.profileToken)
        } catch {
            await disableSiloAlerts()
            await PushHookRelay.remove(.silo, hookID: hook.hookId)
            throw error
        }
    }

    func disableSiloAlerts() async {
        guard let current = session, let registration = SiloAlertRegistration.saved(for: current.accountID) else { return }
        if let webhookID = registration.webhookID, let link = current.siloLink, let siloClient {
            await siloClient.deleteWebhook(id: webhookID, profileID: link.profileID, profileToken: link.profileToken)
        }
        await PushHookRelay.remove(.silo, hookID: registration.hookID)
        SiloAlertRegistration.save(nil, for: current.accountID)
    }

    func sendSiloTestAlert() async -> String? {
        guard let link = session?.siloLink, let siloClient, let webhookID = siloAlertRegistration?.webhookID else {
            return "Turn on Notifications first."
        }
        do {
            let result = try await siloClient.testWebhook(id: webhookID, profileID: link.profileID, profileToken: link.profileToken)
            return result.ok ? nil : (result.message ?? "Silo could not reach Zelefin's push service.")
        } catch {
            return error.localizedDescription
        }
    }

    /// A new APNs token goes to the push service under the same hook, so Silo's webhook stays valid.
    private func refreshSiloAlertToken(_ token: String) async {
        guard let accountID = session?.accountID, var registration = SiloAlertRegistration.saved(for: accountID),
              registration.token != token
        else { return }
        if await PushHookRelay.update(.silo, hookID: registration.hookID, token: token) {
            registration.token = token
            SiloAlertRegistration.save(registration, for: accountID)
        }
    }

    // MARK: Emby alerts

    var embyAlertRegistration: EmbyAlertRegistration? {
        session.flatMap { EmbyAlertRegistration.saved(for: $0.accountID) }
    }

    /// Registers this iPhone with the push service and adds its address to the user's notifications in Emby.
    /// When Emby refuses, the registration is kept so an admin can add the address by hand.
    func enableEmbyAlerts(categoryIDs: Set<String>) async throws {
        guard let embyLibrary, let accountID = session?.accountID else { return }
        guard let token = PushNotificationCenter.storedToken else { throw EmbyAlertError.noPushToken }
        var registration = EmbyAlertRegistration.saved(for: accountID)
        if registration == nil || registration?.token != token {
            if let old = registration { await PushHookRelay.remove(.emby, hookID: old.hookID) }
            let hook = try await PushHookRelay.register(.emby, token: token)
            registration = EmbyAlertRegistration(
                hookID: hook.hookId,
                url: hook.url,
                token: token,
                entryID: registration?.entryID,
                categoryIDs: []
            )
        }
        guard var registration else { return }
        registration.categoryIDs = EmbyAlertCategory.all.map(\.id).filter(categoryIDs.contains)
        EmbyAlertRegistration.save(registration, for: accountID)
        registration.entryID = try await embyLibrary.saveAlertWebhook(
            entryID: registration.entryID,
            url: registration.url,
            events: registration.events,
            name: "Zelefin · \(DeviceIdentity.deviceName)"
        )
        EmbyAlertRegistration.save(registration, for: accountID)
    }

    func disableEmbyAlerts() async {
        guard let accountID = session?.accountID, let registration = EmbyAlertRegistration.saved(for: accountID) else { return }
        if let entryID = registration.entryID {
            await embyLibrary?.deleteAlertWebhook(entryID: entryID)
        }
        await PushHookRelay.remove(.emby, hookID: registration.hookID)
        EmbyAlertRegistration.save(nil, for: accountID)
    }

    func sendEmbyTestAlert() async -> String? {
        guard let embyLibrary, let registration = embyAlertRegistration else { return "Turn on Notifications first." }
        do {
            try await embyLibrary.testAlertWebhook(url: registration.url, events: registration.events)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// A new APNs token goes to the push service under the same hook, so Emby's address stays valid.
    private func refreshEmbyAlertToken(_ token: String) async {
        guard let accountID = session?.accountID, var registration = EmbyAlertRegistration.saved(for: accountID),
              registration.token != token
        else { return }
        if await PushHookRelay.update(.emby, hookID: registration.hookID, token: token) {
            registration.token = token
            EmbyAlertRegistration.save(registration, for: accountID)
        } else {
            try? await enableEmbyAlerts(categoryIDs: Set(registration.categoryIDs))
        }
    }

    /// Registers this iPhone again, then asks the plugin to push a test alert to it.
    func sendCompanionTestAlert() async -> String? {
        guard companionAvailable, let client else { return "Install the Zelefin plugin first." }
        guard await PushNotificationCenter.renewToken(), let token = PushNotificationCenter.storedToken else {
            return "Apple didn’t give this device a push token. Check its connection, restart it, then try again."
        }
        let companion = ZelefinCompanionClient(client: client)
        // Without this check another device's test would pass for this one's.
        guard await companion.registerDevice(token: token) else {
            return "The server could not register this device for alerts."
        }
        return await companion.sendTest()
    }

    func registerCompanionPushIfNeeded() async {
        guard companionAvailable else { return }
        await registerCompanionPush()
    }

    /// Registers again each time the app opens, so a registration that failed or was dropped comes back
    /// without a fresh launch.
    func renewCompanionPush() async {
        guard let current = client, !isSiloServer, LibraryAlertSettings.isEnabled else { return }
        if !companionAvailable {
            guard await ZelefinCompanionClient(client: current).config() != nil, client === current else { return }
            companionAvailable = true
            CompanionSettings.pluginInstalled = true
        }
        await registerCompanionPush()
    }

    /// Removes this phone from the plugin so it stops sending alerts here. The Notifications
    /// switch calls this; the plugin only knows the switch is off once the row is gone.
    func unregisterCompanionPush() async {
        guard let client else { return }
        await ZelefinCompanionClient(client: client).deleteDevice()
    }

    private func registerCompanionPush() async {
        guard LibraryAlertSettings.isEnabled else { return }
        guard await PushNotificationCenter.requestPermissionIfNeeded() else { return }
        if let token = PushNotificationCenter.storedToken {
            await registerPushToken(token)
        }
    }

    func detectIntroSkipper() async {
        await refreshSessionCapabilities()
    }

    func refreshSessionCapabilities() async {
        await refreshAdministratorStatus()
        await detectPlugins()
        downloadsAvailable = await (library?.downloadsAvailable() ?? true)
        if let embyLibrary {
            embyLiveTVEnabled = (try? await embyLibrary.liveTVInfoEnabled()) ?? false
            embyWebhooksAvailable = await embyLibrary.offersWebhooks()
        }
    }

    func refreshAdministratorStatus() async {
        if let embyLibrary {
            guard let user = try? await embyLibrary.currentUser() else { return }
            isAdministrator = user.policy?.isAdministrator == true
            enableSubtitleManagement = user.policy?.enableSubtitleManagement == true
            return
        }
        guard let client else { return }
        do {
            let user = try await client.send(Paths.getCurrentUser).value
            // Silo's Jellyfin-compatible API has no administration routes, so its admins get none of Zelefin's server tools.
            isAdministrator = user.policy?.isAdministrator == true && !isSiloServer
            enableSubtitleManagement = user.policy?.enableSubtitleManagement == true
        } catch {
            // Keep the last known admin flag so a blip cannot hide admin tools.
        }
    }

    func userAdminClient() throws -> any UserAdministering {
        guard isAdministrator else {
            throw ZelefinError.server("Sign in with an administrator to manage users.")
        }
        if let embyLibrary {
            return EmbyUserAdminClient(api: embyLibrary.api)
        }
        guard let client else {
            throw ZelefinError.server("Sign in with an administrator to manage users.")
        }
        return JellyfinUserAdminClient(client: client)
    }

    /// The signed-in Jellyfin/Emby user record (policy, configuration, activity).
    func currentUserDto() async throws -> UserDto {
        if let embyLibrary {
            return try await embyLibrary.currentUser()
        }
        guard let client else {
            throw ZelefinError.server("Sign in to view this profile.")
        }
        return try await client.send(Paths.getCurrentUser).value
    }

    func applyRenamedCurrentUser(_ name: String) {
        guard var saved = session else { return }
        saved.userName = name
        session = saved
        persist(saved)
    }

    func purgeArtworkCache(_ kind: ArtworkImageKind?) {
        if let kind {
            ArtworkCache.shared.remove(kind)
        } else {
            ArtworkCache.shared.removeAll()
        }
        artworkRevision += 1
    }

    /// Jellyfin keeps the same image URL after a replace until tags change, so
    /// evict the cached bytes and ask on-screen posters to load again.
    func noteLibraryArtworkChanged(for item: MediaItem, refreshed: MediaItem? = nil) {
        evictArtwork(for: item)
        if let refreshed {
            evictArtwork(for: refreshed)
            homeLayout = homeLayout.replacing(refreshed)
            if var snapshot = itemDetailMemory[refreshed.id] {
                snapshot.item = refreshed
                itemDetailMemory[refreshed.id] = snapshot
            }
        }
        artworkRevision += 1
    }

    private func evictArtwork(for item: MediaItem) {
        guard let library else { return }
        var urls = library.cacheableArtworkURLs(for: item)
        for height in [480, 900] {
            if let url = library.primaryURL(for: item, maxHeight: height) {
                urls.append(url)
            }
        }
        ArtworkCache.shared.remove(urls: urls)
    }

    func purgeMetadataCache(_ folder: MetadataCacheFolder?) {
        CacheInventory.removeMetadata(folder)
        if folder == nil || folder == .itemDetail {
            itemDetailMemory = [:]
        }
        if folder == nil || folder == .home {
            homeLayout = HomeLayout(featured: [], sections: [])
            libraries = []
            libraryRoomCatalogs = [:]
        memoryCatalogs = [:]
        indexedCatalogKinds = []
            libraryPage = LibraryPageCache()
        }
    }

    func refreshMissingMetadata() async {
        await refreshHome()
        if let session {
            startPosterPrefetch(for: session)
        }
    }

    private func refreshTmdbCatalog() async {
        guard let library else {
            tmdbCatalog = JellyfinTmdbCatalog()
            return
        }
        guard tmdbCatalog.movieIDs.isEmpty, tmdbCatalog.seriesIDs.isEmpty else { return }
        tmdbCatalog = await library.tmdbCatalog()
    }

    private func restoreSnapshot(for saved: SavedSession) {
        guard let snapshot = try? snapshotStore.load(userID: saved.userID, serverURL: saved.serverURL) else {
            return
        }
        guard !snapshot.home.sections.isEmpty else { return }
        homeLayout = HomeLayout(
            featured: snapshot.home.featured,
            sections: snapshot.home.sections.filter { !$0.isRecentlyAddedCollections }
        )
        libraries = snapshot.libraries
        if var page = snapshot.libraryPage, !page.catalog.isEmpty {
            // Shown at once, then refreshed once this launch.
            page.isLoaded = false
            libraryPage = page
        }
        homeError = nil
        isLoadingHome = false
    }

    /// Keeps the Library tab's cards for the next launch.
    func saveLibraryPage() {
        persistSnapshot()
    }

    private func persistSnapshot() {
        guard let session, !homeLayout.sections.isEmpty else { return }
        let snapshot = HomeSnapshot(
            version: HomeSnapshot.currentVersion,
            userID: session.userID,
            serverHost: HomeSnapshot.host(from: session.serverURL),
            savedAt: Date(),
            home: homeLayout,
            libraries: libraries,
            libraryPage: libraryPage.catalog.isEmpty ? nil : libraryPage
        )
        try? snapshotStore.save(snapshot)
    }

    func cachedItemDetail(itemID: String) -> ItemDetailSnapshot? {
        if let snapshot = itemDetailMemory[itemID] {
            return snapshot
        }
        guard let session else { return nil }
        guard let snapshot = try? itemDetailStore.load(
            userID: session.userID,
            serverURL: session.serverURL,
            itemID: itemID
        ) else {
            return nil
        }
        itemDetailMemory[itemID] = snapshot
        return snapshot
    }

    func persistItemDetail(
        item: MediaItem,
        trailers: [TitleTrailer],
        extras: [TitleExtra] = [],
        related: [MediaItem],
        credits: [CreditPerson],
        collections: [ItemCollectionMembership],
        seasons: [MediaItem],
        episodes: [MediaItem],
        selectedSeasonID: String?
    ) {
        guard let session else { return }
        let snapshot = ItemDetailSnapshot(
            version: ItemDetailSnapshot.currentVersion,
            userID: session.userID,
            serverHost: SnapshotCoding.host(from: session.serverURL),
            itemID: item.id,
            savedAt: Date(),
            item: item,
            trailers: trailers,
            extras: extras,
            related: related,
            credits: credits,
            collections: collections,
            seasons: seasons,
            episodes: episodes,
            selectedSeasonID: selectedSeasonID
        )
        itemDetailMemory[item.id] = snapshot
        try? itemDetailStore.save(snapshot)
    }

    private func loadHome(force: Bool) async {
        guard let library else { return }
        if !force, !homeLayout.sections.isEmpty || isLoadingHome { return }

        homeTask?.cancel()
        let task = Task { [library] in
            await self.fetchHome(using: library)
        }
        homeTask = task
        await task.value
    }

    private func fetchHome(using library: any LibraryServing) async {
        let showingCachedHome = !homeLayout.sections.isEmpty
        isLoadingHome = !showingCachedHome
        var continueWatching: [MediaItem] = []
        var nextUp: [MediaItem] = []
        var recentlyWatched: [MediaItem] = []
        var featured: [MediaItem] = []
        var librarySections: [HomeSection] = []
        var collections: HomeSection?
        var genres: HomeSection?
        var catalog: [MediaLibrary] = []
        var recommendations: [HomeSection] = []
        var upcoming: [MediaItem] = []
        var customRows: [HomeSection] = []
        let catalogLibraries = libraries

        await withTaskGroup(of: HomeFeedChunk.self) { group in
            group.addTask { .continueWatching(await library.resumeItemsIgnoringErrors()) }
            group.addTask { .nextUp(await library.nextUpItemsIgnoringErrors()) }
            group.addTask { .recentlyWatched(await library.recentlyWatchedIgnoringErrors()) }
            group.addTask { .featured(await library.featuredItemsIgnoringErrors()) }
            group.addTask {
                let bundle = await library.libraryHomeIgnoringErrors()
                return .libraryHome(libraries: bundle.libraries, sections: bundle.sections)
            }
            group.addTask { .collections(await library.collectionsSectionIgnoringErrors()) }
            group.addTask { .genres(await library.genresSectionIgnoringErrors()) }
            group.addTask { .recommendations(await library.movieRecommendationsIgnoringErrors()) }
            group.addTask { .upcoming(await library.upcomingEpisodesIgnoringErrors()) }
            group.addTask {
                var libs = catalogLibraries
                if libs.isEmpty {
                    libs = (try? await library.libraries()) ?? []
                }
                let sections = await CustomHomeRows.fetchSections(libraries: libs, using: library)
                return .customRows(sections)
            }

            for await chunk in group {
                if Task.isCancelled { break }
                switch chunk {
                case let .continueWatching(items):
                    continueWatching = items
                case let .nextUp(items):
                    nextUp = items
                case let .recentlyWatched(items):
                    recentlyWatched = items
                case let .featured(items):
                    featured = items
                case let .libraryHome(items, sections):
                    catalog = items
                    librarySections = sections
                case let .collections(section):
                    collections = section
                case let .genres(section):
                    genres = section
                case let .recommendations(sections):
                    recommendations = sections
                case let .upcoming(items):
                    upcoming = items
                case let .customRows(sections):
                    customRows = sections
                }

                guard !showingCachedHome else { continue }
                publishHome(
                    continueWatching: continueWatching,
                    nextUp: nextUp,
                    featured: featured,
                    librarySections: librarySections,
                    collections: collections,
                    genres: genres,
                    recentlyWatched: recentlyWatched,
                    catalog: catalog,
                    recommendations: recommendations,
                    upcoming: upcoming,
                    customRows: customRows,
                    persist: false
                )
            }
        }

        if Task.isCancelled { return }

        publishHome(
            continueWatching: continueWatching,
            nextUp: nextUp,
            featured: featured,
            librarySections: librarySections,
            collections: collections,
            genres: genres,
            recentlyWatched: recentlyWatched,
            catalog: catalog,
            recommendations: recommendations,
            upcoming: upcoming,
            customRows: customRows,
            persist: true
        )

        if homeLayout.sections.isEmpty {
            homeError = "The server did not return any titles."
            ZelefinLog.warning("Home", "Home came back empty; the Network entries above show which requests failed")
        }
        isLoadingHome = false
        if let session, !ReviewDemo.isSession(session) {
            startPosterPrefetch(for: session)
        }
    }

    private func publishHome(
        continueWatching: [MediaItem],
        nextUp: [MediaItem],
        featured: [MediaItem],
        librarySections: [HomeSection],
        collections: HomeSection?,
        genres: HomeSection?,
        recentlyWatched: [MediaItem],
        catalog: [MediaLibrary],
        recommendations: [HomeSection],
        upcoming: [MediaItem],
        customRows: [HomeSection],
        persist: Bool
    ) {
        let continueWatching = HomeQueueHideStore.filter(
            continueWatching,
            userID: session?.userID,
            surface: .continueWatching
        )
        let nextUp = HomeQueueHideStore.filter(
            nextUp,
            userID: session?.userID,
            surface: .nextUp
        )
        let merge = HomeLayoutPreferences.mergeContinueAndNextUp
        let sections = HomeLayoutPreferences.assemble(
            resume: continueWatching,
            nextUp: nextUp,
            merge: merge,
            libraries: librarySections,
            collections: collections,
            genres: genres,
            recentlyWatched: recentlyWatched,
            recommendations: recommendations,
            upcoming: upcoming
        ) + customRows

        if !catalog.isEmpty {
            libraries = catalog
        }

        guard !sections.isEmpty else { return }
        homeLayout = HomeLayout(
            featured: HomeLayoutPreferences.hero(
                recentlyAdded: featured,
                continueWatching: continueWatching,
                nextUp: nextUp,
                recentlyWatched: recentlyWatched,
                recommendations: recommendations
            ),
            sections: sections
        )
        homeError = nil
        isLoadingHome = false
        if persist {
            persistSnapshot()
        }
    }

    private func persistNowPlaying() {
        guard let accountID = session?.accountID else { return }
        NowPlayingStore.save(nowPlayingItem, for: accountID)
    }

    private func restoreNowPlaying() {
        nowPlayingItem = session.flatMap { NowPlayingStore.item(for: $0.accountID) }
    }
}

struct LibraryPageCache: Equatable, Sendable, Codable {
    var catalog: [MediaLibrary] = []
    var covers: [String: [MediaItem]] = [:]
    var roomCounts: [String: LibraryRoomCounts] = [:]
    var catalogCounts: ServerCatalogCounts?
    var detailedLibraryIDs: Set<String> = []
    var isLoaded = false
}

enum NowPlayingStore: Sendable {
    static func item(for accountID: String, defaults: UserDefaults = .standard) -> MediaItem? {
        guard let data = defaults.data(forKey: key(accountID)) else { return nil }
        return try? JSONDecoder().decode(MediaItem.self, from: data)
    }

    static func save(_ item: MediaItem?, for accountID: String, defaults: UserDefaults = .standard) {
        guard let item, let data = try? JSONEncoder().encode(item) else {
            defaults.removeObject(forKey: key(accountID))
            return
        }
        defaults.set(data, forKey: key(accountID))
    }

    static func key(_ accountID: String) -> String {
        "zelefin.now-playing.\(accountID)"
    }
}

/// Silo sign-in after the password, before a household profile is picked.
struct SiloPendingSignIn: Sendable {
    let client: SiloAccountClient
    let nativeURL: URL
    let compatURL: URL
    let profiles: [SiloProfile]
    let avatarUploadEnabled: Bool
    /// Shown above the profiles when Silo's Jellyfin-compatible address only works at home.
    var addressWarning: String? = nil
}

package app.zelefin.client

import app.zelefin.client.evey.sendSessionMessage
import app.zelefin.client.evey.sendSessionControl
import app.zelefin.client.evey.playbackSessions
import android.app.Application
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import app.zelefin.client.network.HomeNetwork
import app.zelefin.client.network.HomeNetworkProfile
import app.zelefin.client.network.HomeNetworkStore
import app.zelefin.client.network.ServerAddress
import app.zelefin.client.network.ServerRoute
import app.zelefin.client.session.AccountPhoto
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import app.zelefin.client.emby.EmbyApi
import app.zelefin.client.emby.EmbyLibrary
import app.zelefin.client.evey.EveyApi
import app.zelefin.client.evey.EveyLibrary
import app.zelefin.client.evey.playbackPreferences
import app.zelefin.client.evey.savePlaybackPreferences
import app.zelefin.client.evey.EveyProfile
import app.zelefin.client.evey.EveyTokens
import app.zelefin.client.emby.EmbySocket
import app.zelefin.client.emby.EmbySocketEvent
import app.zelefin.client.emby.accountRights
import app.zelefin.client.emby.changeOwnPassword as changeEmbyPassword
import app.zelefin.client.emby.activityLog
import app.zelefin.client.emby.adminMediaFolders
import app.zelefin.client.emby.adminUser
import app.zelefin.client.emby.adminUsers
import app.zelefin.client.emby.addToCollection
import app.zelefin.client.emby.applyIdentify
import app.zelefin.client.emby.collectionEditor
import app.zelefin.client.evey.createPlaylist
import app.zelefin.client.evey.kidsProfiles
import app.zelefin.client.evey.saveSchedule
import app.zelefin.client.evey.scheduleState
import app.zelefin.client.evey.unlockSchedule
import app.zelefin.client.evey.playlistEditor
import app.zelefin.client.evey.setPlaylistMember
import app.zelefin.client.emby.createCollection
import app.zelefin.client.emby.currentAccount
import app.zelefin.client.emby.signedInUser
import app.zelefin.client.emby.deleteLibraryItem
import app.zelefin.client.emby.deleteUserImage
import app.zelefin.client.emby.displayPreferenceCustomPrefs
import app.zelefin.client.emby.downloadRemoteArtwork
import app.zelefin.client.emby.parentalRatings
import app.zelefin.client.emby.playOnSession
import app.zelefin.client.emby.playbackSessions
import app.zelefin.client.emby.refreshItemMetadata
import app.zelefin.client.emby.remoteArtwork
import app.zelefin.client.emby.removeFromCollection
import app.zelefin.client.emby.renameUser
import app.zelefin.client.emby.resetUserPassword
import app.zelefin.client.emby.scanLibraries
import app.zelefin.client.emby.scheduledTasks
import app.zelefin.client.emby.serverBranding
import app.zelefin.client.emby.searchIdentify
import app.zelefin.client.emby.sendSessionControl
import app.zelefin.client.emby.sendSessionMessage
import app.zelefin.client.emby.setUserPassword
import app.zelefin.client.emby.setWatchlisted
import app.zelefin.client.emby.startScheduledTask
import app.zelefin.client.emby.stopScheduledTask
import app.zelefin.client.emby.updateDisplayPreferenceCustomPrefs
import app.zelefin.client.emby.updateItemMetadata
import app.zelefin.client.emby.updateUserPolicy
import app.zelefin.client.emby.watchlistItems
import app.zelefin.client.jellyfin.SessionControl
import app.zelefin.client.jellyfin.UserPolicyDraft
import app.zelefin.client.jellyfin.sendSessionControl
import app.zelefin.client.jellyfin.sendSessionMessage
import app.zelefin.client.jellyfin.setLikes
import app.zelefin.client.session.SessionDisplayMessage
import app.zelefin.client.session.SessionMessageCenter
import app.zelefin.client.jellyfin.CollectionEditor
import app.zelefin.client.jellyfin.JellyfinLibrary
import app.zelefin.client.jellyfin.JellyfinScope
import app.zelefin.client.jellyfin.RemoteArtworkKind
import app.zelefin.client.jellyfin.RemoteImageChoice
import app.zelefin.client.jellyfin.RemoteSession
import app.zelefin.client.jellyfin.SyncPlayGroup
import app.zelefin.client.jellyfin.deleteLibraryItem
import app.zelefin.client.jellyfin.downloadRemoteArtwork
import app.zelefin.client.jellyfin.playOnSession
import app.zelefin.client.jellyfin.playbackSessions
import app.zelefin.client.jellyfin.refreshItemMetadata
import app.zelefin.client.jellyfin.remoteArtwork
import app.zelefin.client.jellyfin.reportedDeviceId
import app.zelefin.client.jellyfin.applyIdentify
import app.zelefin.client.jellyfin.randomTitle
import app.zelefin.client.jellyfin.searchIdentify
import app.zelefin.client.jellyfin.setWatchlisted
import app.zelefin.client.jellyfin.updateItemMetadata
import app.zelefin.client.jellyfin.watchlistItems
import app.zelefin.client.jellyfin.syncPlayCreateGroup
import app.zelefin.client.jellyfin.activityLog
import app.zelefin.client.jellyfin.adminMediaFolders
import app.zelefin.client.jellyfin.adminUser
import app.zelefin.client.jellyfin.adminUsers
import app.zelefin.client.jellyfin.changeOwnPassword
import app.zelefin.client.jellyfin.createServerBackup
import app.zelefin.client.jellyfin.deleteSplashscreen
import app.zelefin.client.jellyfin.deleteUserImage
import app.zelefin.client.jellyfin.parentalRatings
import app.zelefin.client.jellyfin.renameUser
import app.zelefin.client.jellyfin.resetUserPassword
import app.zelefin.client.jellyfin.restoreServerBackup
import app.zelefin.client.jellyfin.scanLibraries
import app.zelefin.client.jellyfin.scheduledTasks
import app.zelefin.client.jellyfin.serverBackups
import app.zelefin.client.jellyfin.serverBranding
import app.zelefin.client.jellyfin.setUserPassword
import app.zelefin.client.jellyfin.startScheduledTask
import app.zelefin.client.jellyfin.stopScheduledTask
import app.zelefin.client.jellyfin.syncPlayGroups
import app.zelefin.client.jellyfin.updateServerBranding
import app.zelefin.client.jellyfin.updateUserPolicy
import app.zelefin.client.jellyfin.uploadSplashscreen
import app.zelefin.client.jellyfin.syncPlayJoinGroup
import app.zelefin.client.jellyfin.syncPlayLeaveGroup
import app.zelefin.client.jellyfin.syncPlayPause
import app.zelefin.client.jellyfin.syncPlayReady
import app.zelefin.client.jellyfin.syncPlaySeek
import app.zelefin.client.jellyfin.syncPlaySetQueue
import app.zelefin.client.jellyfin.syncPlayStop
import app.zelefin.client.jellyfin.syncPlayUnpause
import app.zelefin.client.plugins.HomeQueueHideStore
import app.zelefin.client.plugins.JellyfinEnhancedHomeSurface
import app.zelefin.client.push.ZelefinPush
import app.zelefin.client.session.SessionSocket
import app.zelefin.client.session.SessionVault
import app.zelefin.client.session.SnapshotStore
import app.zelefin.client.silo.SiloAccountClient
import app.zelefin.client.silo.SiloHandoff
import app.zelefin.client.silo.SiloHousehold
import app.zelefin.client.silo.SiloNotice
import app.zelefin.client.silo.SiloPinPrompt
import app.zelefin.client.silo.SiloProfilePicker
import app.zelefin.core.EmbyAuthResult
import app.zelefin.core.EveyLink
import app.zelefin.core.EmbyDetection
import app.zelefin.core.GatewaySecrets
import app.zelefin.core.ServerKind
import app.zelefin.core.SiloAccount
import app.zelefin.core.SiloAvatarPreset
import app.zelefin.core.SiloProfile
import app.zelefin.core.SiloAddressCheck
import app.zelefin.core.SiloTokens
import app.zelefin.core.HomeFeed
import app.zelefin.core.HomeRowStyle
import app.zelefin.core.HomeSection
import app.zelefin.core.ArtworkUrls
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaVersion
import app.zelefin.core.MediaKind
import app.zelefin.core.PlaybackPlan
import app.zelefin.core.PlaybackResumePolicy
import app.zelefin.core.QuickConnectHandshake
import app.zelefin.core.SavedAccountsCodec
import app.zelefin.core.SavedSession
import app.zelefin.core.ServerUrl
import app.zelefin.core.TitleDetail
import app.zelefin.core.ZelefinException
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import app.zelefin.client.evey.accountUserId
import app.zelefin.client.evey.isServerAdmin
import app.zelefin.client.evey.notificationSettings
import app.zelefin.client.evey.updateNotificationSettings
import kotlinx.coroutines.isActive
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import org.jellyfin.sdk.api.client.exception.InvalidStatusException
import org.jellyfin.sdk.model.api.PlaystateCommand
import org.jellyfin.sdk.model.api.SendCommandType
import app.zelefin.client.downloads.LocalPlayback
import app.zelefin.client.downloads.SessionDownloadBackend
import app.zelefin.client.downloads.ZelefinDownloads
import app.zelefin.client.ui.UnstartedShows
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

/** [Room] is a custom library pinned to the dock; [ZelefinUiState.dockRoomId] says which one. */
enum class AppTab { Home, Movies, Shows, Library, Search, Collections, Favorites, Room }

/** customPrefs keys in the "zelefin" display preferences, same as iOS `DisplayPreferencesSync`. */
private const val SyncTabOrder = "tabOrder"
private const val SyncMerge = "mergeContinueNextUp"
private const val SyncHomeRowOrder = "homeRowOrder"
private const val SyncHomeRowHidden = "homeRowHidden"
private const val SyncHero = "featuredHeroContent"
private const val SyncLibraryOrder = "libraryOrder"
private const val SyncLibraryHidden = "libraryHidden"
private const val SyncLibraryPageHidden = "libraryPageHidden"
private const val SyncCustomHomeRows = CustomHomeRows.SYNC_KEY

private const val EmbyUnsupported = "Zelefin doesn't support this on this server yet."

private typealias BitrateMeasure = suspend (Int, Long, NetworkTransport) -> BitrateProbeResult?

data class LibraryRoom(
    val id: String,
    val name: String,
    val kind: LibraryKind = LibraryKind.Other,
)

sealed interface Screen {
    data object Connect : Screen
    data object Library : Screen
    data class Detail(val id: String, val returnTo: Screen = Library) : Screen
    data class Player(val plan: PlaybackPlan, val returnTo: Screen = Library) : Screen
    data class Browse(val page: BrowsePage, val returnTo: Screen = Library) : Screen
    data class Settings(val returnTo: Screen) : Screen
    data class Profile(val returnTo: Screen) : Screen
    data class SettingsTopic(val id: String, val backTo: Screen) : Screen
}

data class ZelefinUiState(
    val screen: Screen = Screen.Connect,
    val tab: AppTab = AppTab.Home,
    val dockRoomId: String? = null,
    val busy: Boolean = false,
    val message: String? = null,
    val session: SavedSession? = null,
    val home: HomeFeed = HomeFeed(),
    val movies: List<MediaItem> = emptyList(),
    val shows: List<MediaItem> = emptyList(),
    val libraries: List<LibraryRoom> = emptyList(),
    val libraryPath: List<LibraryRoute> = emptyList(),
    val searchPath: List<LibraryRoute> = emptyList(),
    val search: LibrarySearchState = LibrarySearchState(),
    val libraryGrids: Map<LibraryRoute, LibraryGridState> = emptyMap(),
    val libraryOverview: LibraryOverview = LibraryOverview(),
    val libraryLayout: LibraryLayout = LibraryLayout(),
    val librariesLoading: Boolean = false,
    val libraryRefreshing: Boolean = false,
    val detail: TitleDetail? = null,
    val quickConnect: QuickConnectHandshake? = null,
    /** Bumped when the signed-in account changes so avatars reload instead of keeping the previous photo. */
    val avatarRevision: Int = 0,
    val accountPin: AccountPinPrompt? = null,
    val homeRefreshing: Boolean = false,
    val moviesRefreshing: Boolean = false,
    val showsRefreshing: Boolean = false,
    val moviesLoading: Boolean = false,
    val showsLoading: Boolean = false,
    val movieQuery: CatalogBrowseQuery = CatalogBrowseQuery(),
    val showQuery: CatalogBrowseQuery = CatalogBrowseQuery(),
    val movieFilters: CatalogFilterOptions = CatalogFilterOptions(),
    val showFilters: CatalogFilterOptions = CatalogFilterOptions(),
    val gatewayId: String = "",
    val gatewaySecret: String = "",
    val accounts: List<SavedSession> = emptyList(),
    val addAccount: AddAccountState = AddAccountState(),
    val localServerUrl: String? = null,
    val syncPlayGroupId: String? = null,
    val syncPlayGroupName: String? = null,
    val syncPlayPlaylistItemId: String? = null,
    /** Last title played on this account. Drives the dock's mini player. */
    val nowPlaying: MediaItem? = null,
    val siloPicker: SiloProfilePicker? = null,
    val siloPin: SiloPinPrompt? = null,
    val siloNotice: SiloNotice? = null,
    val household: SiloHousehold = SiloHousehold(),
) {
    /** Signed in through Silo's Jellyfin-compatible API, which leaves several Jellyfin features out. */
    val isSiloServer: Boolean get() = session?.isSiloServer == true

    /** Signed in to Emby through its own API; Jellyfin-only features are hidden. */
    val isEmbyServer: Boolean get() = session?.isEmbyServer == true

    /** Signed in to Evey through its own API; Jellyfin-only features are hidden. */
    val isEveyServer: Boolean get() = session?.isEveyServer == true

    val hasJellyfinExtras: Boolean get() = session?.hasJellyfinExtras == true
}

/** Settings → Server Info. Empty fields stay null so the page can show an em dash. */
data class ServerInfoSnapshot(
    val serverName: String? = null,
    val product: String? = null,
    val version: String? = null,
    val operatingSystem: String? = null,
    val activeUrl: String? = null,
    val localAddress: String? = null,
)

sealed interface PlayerDirective {
    data object Play : PlayerDirective
    data object Pause : PlayerDirective
    data class Seek(val seconds: Double) : PlayerDirective
}

/** Settings → Add User. */
data class AddAccountState(
    val busy: Boolean = false,
    val message: String? = null,
    /** A Quick Connect attempt is on screen; [code] arrives once the server issues it. */
    val quickConnect: Boolean = false,
    val code: String? = null,
    /** The user was added, or a profile picker took over: the pop-up can close. */
    val added: Boolean = false,
)

private class PendingEveySignIn(
    val baseUrl: String,
    val tokens: EveyTokens,
    val accountUserId: String,
    val serverName: String?,
    val profiles: List<EveyProfile>,
)

private class PendingSiloSignIn(
    val client: SiloAccountClient,
    val account: SiloAccount,
    val jellyfinUrl: String,
    val serverName: String?,
)

class ZelefinModel(application: Application) : AndroidViewModel(application) {
    private val vault = SessionVault(application)
    private val accountPins = AccountSwitchPin(application)
    private val snapshots = SnapshotStore(application)
    private val layoutStore = LibraryLayoutStore(application)
    private val queryStore = CatalogQueryStore(application)
    private val searchHistory = SearchHistoryStore(application)
    private val nowPlayingStore = NowPlayingStore(application)
    /** Per-title detail More picks (Quality / audio / subtitles / version / skip intros). */
    private val playbackLaunchOptions = mutableMapOf<String, PlaybackLaunchOptions>()
    private val _state = MutableStateFlow(
        ZelefinUiState(libraryLayout = layoutStore.load(), search = LibrarySearchState(recents = searchHistory.load())),
    )
    private var searchJob: Job? = null
    val plugins: PluginsController = PluginsController(
        application = application,
        scope = viewModelScope,
        session = { _state.value.session },
        allSessions = { vault.accounts() },
        tmdbCatalog = { pick({ it.tmdbCatalog() }, { it.tmdbCatalog(userUuid()) }, { it.tmdbCatalog() }) },
        emby = { embyClient() },
        silo = { _state.value.session?.takeIf { it.siloLink != null }?.let { runCatching { siloClientFor(it) }.getOrNull() } },
    )
    val state: StateFlow<ZelefinUiState> = _state.asStateFlow()

    private var jellyfin: JellyfinLibrary? = null
    private var emby: EmbyLibrary? = null
    private var eveyAlertJob: Job? = null
    private var evey: EveyLibrary? = null
        set(value) {
            val old = field
            field = value
            if (old != null && old !== value && _state.value.syncPlayGroupId != null) {
                old.watchRoom.leave()
                _state.update { it.copy(syncPlayGroupId = null, syncPlayGroupName = null) }
            }
            app.zelefin.client.plugins.PluginSettings.eveyRequests = value?.let { app.zelefin.client.evey.EveyRequestCatalog(it.api) }
        }
    /** An Evey sign-in waiting on the "Who's watching?" pick. */
    private var eveyPending: PendingEveySignIn? = null
    private var movieCatalogJob: Job? = null
    private var showCatalogJob: Job? = null
    private var overviewJob: Job? = null
    /** The account whose Library rooms are loaded. Counts still refresh on resume and pull. */
    private var overviewLoadedFor: String? = null
    private val gridJobs = mutableMapOf<LibraryRoute, Job>()
    private var activePlan: PlaybackPlan? = null
    private var lastReported = 0.0
    private var localPlan: PlaybackPlan? = null
    private var quickConnectJob: Job? = null
    private var addAccountJob: Job? = null
    /** A Silo sign-in waiting on the "Who's watching?" pick. */
    private var siloPending: PendingSiloSignIn? = null
    private var siloJob: Job? = null
    private var householdJob: Job? = null
    /** The native Silo client of the current account, keyed by its account id. */
    private var siloClient: Pair<String, SiloAccountClient>? = null
    private val homeNetworks = HomeNetworkStore(application)
    private var routeJob: Job? = null
    private val sessionSocket = SessionSocket(application, viewModelScope)
    private val embySocket = EmbySocket(viewModelScope)
    /** The open player's last reported state, for Emby's PlayPause toggle. */
    private var playerPaused = false
    private val _playerDirectives = MutableSharedFlow<PlayerDirective>(replay = 1, extraBufferCapacity = 8)
    val playerDirectives: SharedFlow<PlayerDirective> = _playerDirectives.asSharedFlow()
    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = refreshRoute()
        override fun onLost(network: Network) = refreshRoute()
    }

    init {
        vault.applyGateway()
        val secrets = vault.loadGateway()
        val dropped = vault.dropLegacySiloSessions()
        val saved = vault.current()?.takeUnless { dropped?.droppedCurrent == true }
        _state.update {
            it.copy(
                gatewayId = secrets.clientId,
                gatewaySecret = secrets.clientSecret,
                session = saved,
                accounts = vault.accounts(),
                message = if (saved == null && dropped != null) SavedAccountsCodec.SiloSignInAgainMessage else null,
            )
        }
        runCatching { application.getSystemService(ConnectivityManager::class.java)?.registerDefaultNetworkCallback(networkCallback) }
        plugins.removeOrphanedWebhookAlerts(vault.accounts().map { it.accountId }.toSet())
        if (saved != null) {
            ZelefinLog.info("Session", "Opened the saved ${serverKind(saved)} account at ${logHost(saved.serverUrl)} without waiting for the server")
            restore(saved)
            _state.update { it.copy(screen = Screen.Library) }
            applyStartPage()
            viewModelScope.launch {
                applyCachedSnapshots(saved)
                refreshLibrary()
            }
            bindSessionSocket(saved)
            refreshHousehold()
        }
    }

    init {
        ZelefinDownloads.attach(application, SessionDownloadBackend(), _state.map { it.session })
        ZelefinDownloads.skipLookup = { item -> plugins.skipSegments(item, ::lookupItem) }
    }

    init {
        addCloseable(AutoCloseable { UnstartedShows.use(viewModelScope, null) })
        viewModelScope.launch {
            _state.map { it.session?.accountId }.distinctUntilChanged().collect { accountId ->
                UnstartedShows.use(viewModelScope, if (accountId == null) null else { id: String -> showEpisodes(id) })
                _state.update { it.copy(nowPlaying = accountId?.let(nowPlayingStore::load)) }
            }
        }
    }

    /**
     * The cached Home feed and catalogs paint the first screen. Decoding them (a full catalog can
     * be megabytes of JSON) on the main thread made the app stutter right after opening.
     */
    private suspend fun applyCachedSnapshots(session: SavedSession) {
        val (home, movies, shows) = withContext(Dispatchers.IO) {
            Triple(
                snapshots.loadHome(session),
                snapshots.loadCatalog(session, "movies"),
                snapshots.loadCatalog(session, "shows"),
            )
        }
        if (_state.value.session?.accountId != session.accountId) return
        _state.update {
            it.copy(
                home = home?.first?.let(::visibleHome) ?: it.home,
                libraries = if (it.libraries.isEmpty()) home?.second.orEmpty() else it.libraries,
                movies = if (it.movies.isEmpty()) movies.orEmpty() else it.movies,
                shows = if (it.shows.isEmpty()) shows.orEmpty() else it.shows,
            )
        }
    }

    fun playNowPlaying() {
        _state.value.nowPlaying?.let { play(it) }
    }

    fun clearNowPlaying() {
        val accountId = _state.value.session?.accountId ?: return
        _state.update { it.copy(nowPlaying = null) }
        nowPlayingStore.save(null, accountId)
    }

    private fun rememberNowPlaying(item: MediaItem) {
        val accountId = _state.value.session?.accountId ?: return
        _state.update { it.copy(nowPlaying = item) }
        nowPlayingStore.save(item, accountId)
    }

    private fun noteNowPlayingPosition(itemId: String, positionSeconds: Double) {
        val current = _state.value.nowPlaying ?: return
        if (current.id != itemId || positionSeconds <= 0.0) return
        rememberNowPlaying(current.copy(playbackPosition = positionSeconds))
    }

    fun saveGateway(id: String, secret: String) {
        vault.saveGateway(GatewaySecrets(id.trim(), secret.trim()))
        _state.update { it.copy(gatewayId = id.trim(), gatewaySecret = secret.trim()) }
    }

    fun testConnection(rawUrl: String) {
        launch("Checking the server…") {
            val url = ServerAddress.resolve(rawUrl)
            if (SiloAccountClient.isSiloAddress(url)) {
                _state.update { it.copy(busy = false, message = "Silo is reachable.") }
                return@launch
            }
            if (isEmbyAddress(url, required = false)) {
                _state.update { it.copy(busy = false, message = "Emby is reachable.") }
                return@launch
            }
            if (EveyApi.detect(url) != null) {
                _state.update { it.copy(busy = false, message = "Evey is reachable.") }
                return@launch
            }
            val library = JellyfinLibrary(getApplication(), url)
            val reachability = library.probe()
            val message = when {
                !reachability.isReachable -> reachability.message
                library.detectSiloServer() == true -> "Silo is reachable."
                else -> "Jellyfin is reachable."
            }
            _state.update { it.copy(busy = false, message = message) }
        }
    }

    fun signIn(rawUrl: String, username: String, password: String, type: SignInServerType) {
        ZelefinLog.info("Session", "Signing in to ${logHost(rawUrl)} as ${type.name}")
        launch("Signing in…") {
            val url = ServerAddress.resolve(rawUrl)
            val route = SignInRouting.route(
                type,
                SiloAccountClient.isSiloAddress(url),
                isSiloCompatAddress = { isSiloCompatAddress(url) },
                isEmbyAddress = { isEmbyAddress(url, required = type == SignInServerType.Emby) },
                isEveyAddress = { EveyApi.detect(url) != null },
            )
            when (route) {
                SignInRoute.SiloNative -> {
                    openSiloPicker(url, username.trim(), password)
                    _state.update { it.copy(busy = false, message = null) }
                }
                SignInRoute.Jellyfin -> signInJellyfin(url, username, password)
                SignInRoute.Emby -> signInEmby(url, username, password)
                SignInRoute.Evey -> {
                    openEveyPicker(url, username.trim(), password)
                    _state.update { it.copy(busy = false, message = null) }
                }
                is SignInRoute.Refused -> throw ZelefinException.server(
                    if (type == SignInServerType.Evey) whatIsThisServer(url) ?: route.message else route.message,
                )
            }
        }
    }

    /** Names the server behind an address that was entered under Evey, so a mix-up reads as one. */
    private suspend fun whatIsThisServer(url: String): String? = when {
        SiloAccountClient.isSiloAddress(url) -> "This is a Silo server. Choose Silo."
        isEmbyAddress(url, required = false) -> SignInRouting.EmbyAddressMessage
        runCatching { JellyfinLibrary(getApplication(), url).probe().isReachable }.getOrDefault(false) ->
            "This is a Jellyfin server. Choose Jellyfin."
        else -> null
    }

    /**
     * Emby's public info has no `ProductName`. When [required], an address that does not answer
     * reports why instead of reading as "not Emby".
     */
    private suspend fun isEmbyAddress(url: String, required: Boolean): Boolean {
        val info = EmbyApi.publicInfo(url)
        if (info == null && required) {
            val reachability = EmbyLibrary(getApplication(), url).probe()
            if (!reachability.isReachable) throw ZelefinException.server(reachability.message)
        }
        return info != null && EmbyDetection.isEmby(info)
    }

    /** Silo's Jellyfin-compatible API, by its branding; an unreachable server reports why instead. */
    private suspend fun isSiloCompatAddress(url: String): Boolean {
        val library = JellyfinLibrary(getApplication(), url)
        library.detectSiloServer()?.let { return it }
        val reachability = library.probe()
        if (!reachability.isReachable) throw ZelefinException.server(reachability.message)
        return false
    }

    /** `username#profile` only means something on Silo's Jellyfin-compatible address. */
    private suspend fun isSiloSignIn(url: String, username: String): Boolean =
        !username.contains('#') && SiloAccountClient.isSiloAddress(url)

    /** Native Silo sign-in, then the household profiles and the Jellyfin-compatible address for the picker. */
    private suspend fun openSiloPicker(url: String, username: String, password: String) {
        if (username.isEmpty()) throw ZelefinException.server("Enter a username.")
        val client = SiloAccountClient(url, onTokens = ::persistSiloTokens)
        val signIn = client.login(username, password)
        try {
            val info = client.connectInfo()
            val jellyfinUrl = info.requireJellyfinUrl()
            val profiles = client.profiles().items
            siloPending?.client?.let(::logOutSiloQuietly)
            siloPending = PendingSiloSignIn(client, signIn.account, jellyfinUrl, info.serverName)
            _state.update {
                it.copy(
                    siloPicker = SiloProfilePicker(
                        info.serverName ?: "Silo",
                        signIn.account.username,
                        profiles,
                        warning = SiloAddressCheck.remoteWarning(url, jellyfinUrl),
                    ),
                    siloPin = null,
                )
            }
        } catch (error: Throwable) {
            logOutSiloQuietly(client)
            throw error
        }
    }

    // MARK: Evey

    private fun EveyProfile.asHouseholdProfile() =
        SiloProfile(id = id, name = name, avatarUrl = avatarUrl, hasPin = hasPin, isChild = isKids, isPrimary = isDefault)

    /** Evey's own sign-in, then the account's profiles for "Who's watching?". */
    private suspend fun openEveyPicker(url: String, username: String, password: String) {
        if (username.isEmpty()) throw ZelefinException.server("Enter a username.")
        openEveyPicker(url, EveyApi.login(url, username, password))
    }

    private suspend fun openEveyPicker(url: String, login: app.zelefin.client.evey.EveyLogin) {
        val profiles = EveyApi.profiles(url, login.tokens.access, login.userId)
        if (profiles.isEmpty()) throw ZelefinException.server("This Evey account has no profiles.")
        val serverName = EveyApi.detect(url)
        eveyPending = PendingEveySignIn(url, login.tokens, login.userId, serverName, profiles)
        _state.update {
            it.copy(
                siloPicker = SiloProfilePicker(serverName ?: "Evey", login.userName, profiles.map { p -> p.asHouseholdProfile() }),
                siloPin = null,
            )
        }
    }

    private fun linkEveyProfile(profile: SiloProfile, pin: String?) {
        val pending = eveyPending ?: return
        siloJob?.cancel()
        _state.update {
            it.copy(
                siloPicker = it.siloPicker?.copy(busyProfileId = profile.id, message = null),
                siloPin = it.siloPin?.copy(busy = true, message = null),
            )
        }
        siloJob = viewModelScope.launch {
            runCatching {
                val proof = pin?.let { EveyApi.verifyPin(pending.baseUrl, pending.tokens.access, profile.id, it) }
                val tokens = EveyApi.switchProfile(pending.baseUrl, pending.tokens.refresh, profile.id, proof)
                eveySession(pending.baseUrl, pending.serverName, pending.accountUserId, profile, tokens)
            }.onSuccess { session ->
                eveyPending = null
                vault.save(session)
                activate(session)
            }.onFailure { error ->
                if (error is CancellationException) return@onFailure
                val message = error.message ?: "Evey could not open this profile."
                _state.update {
                    if (it.siloPin != null) {
                        it.copy(siloPin = it.siloPin.copy(busy = false, message = message), siloPicker = it.siloPicker?.copy(busyProfileId = null))
                    } else {
                        it.copy(siloPicker = it.siloPicker?.copy(busyProfileId = null, message = message))
                    }
                }
            }
        }
    }

    private fun eveySession(url: String, serverName: String?, accountUserId: String, profile: SiloProfile, tokens: EveyTokens) = SavedSession(
        serverUrl = url,
        accessToken = tokens.access,
        userId = profile.id,
        userName = profile.name,
        deviceId = vault.deviceId,
        serverName = serverName,
        serverKind = ServerKind.Evey,
        eveyLink = EveyLink(tokens.refresh, accountUserId, profile.id, profile.name, profile.hasPin),
    )

    private fun switchEveyProfile(session: SavedSession, profile: SiloProfile, pin: String?) {
        val link = session.eveyLink ?: return
        val library = evey ?: return
        if (profile.id == session.userId) return
        if (_state.value.household.switchingTo != null) return
        if (profile.hasPin && pin == null) {
            _state.update { it.copy(siloPin = SiloPinPrompt(profile)) }
            return
        }
        siloJob?.cancel()
        _state.update {
            it.copy(
                household = it.household.copy(switchingTo = profile.id, message = null),
                siloPin = it.siloPin?.copy(busy = true, message = null),
            )
        }
        siloJob = viewModelScope.launch {
            runCatching {
                val proof = pin?.let { EveyApi.verifyPin(session.serverUrl, library.api.accessToken, profile.id, it) }
                val tokens = EveyApi.switchProfile(session.serverUrl, library.api.refreshToken, profile.id, proof)
                eveySession(session.serverUrl, session.serverName, link.accountUserId, profile, tokens)
            }.onSuccess { next ->
                if (_state.value.session?.accountId != session.accountId) return@onSuccess
                vault.replace(session.accountId, next)
                activate(next)
            }.onFailure { error ->
                if (error is CancellationException) return@onFailure
                val message = error.message ?: "Evey could not switch to ${profile.name}."
                _state.update {
                    val pinOpen = it.siloPin != null
                    it.copy(
                        household = it.household.copy(switchingTo = null, message = message),
                        siloPin = if (pinOpen) it.siloPin?.copy(busy = false, message = message) else null,
                        siloNotice = if (pinOpen) null else SiloNotice("Couldn’t Switch Profile", message),
                    )
                }
            }
        }
    }

    private fun loadEveyHousehold(session: SavedSession) {
        val link = session.eveyLink ?: return
        if (householdJob?.isActive == true) return
        householdJob = viewModelScope.launch {
            val library = evey ?: return@launch
            runCatching { EveyApi.profiles(session.serverUrl, library.api.accessToken, link.accountUserId) }
                .onSuccess { profiles ->
                    if (_state.value.session?.accountId != session.accountId) return@onSuccess
                    _state.update { it.copy(household = SiloHousehold(profiles = profiles.map { p -> p.asHouseholdProfile() })) }
                }
        }
    }

    private fun makeEvey(saved: SavedSession): EveyLibrary =
        EveyLibrary(
            getApplication(),
            saved.serverUrl,
            accessToken = saved.accessToken,
            refreshToken = saved.eveyLink?.refreshToken.orEmpty(),
            profileId = saved.userId,
            deviceId = saved.deviceId,
            onTokens = { tokens -> persistEveyTokens(saved.accountId, tokens) },
        )

    /** The session token is renewed every 15 minutes and the refresh token rotates with it; keep both. */
    private fun persistEveyTokens(accountId: String, tokens: EveyTokens) {
        val saved = vault.accounts().firstOrNull { it.accountId == accountId } ?: return
        val link = saved.eveyLink ?: return
        val updated = saved.copy(accessToken = tokens.access, eveyLink = link.copy(refreshToken = tokens.refresh))
        vault.save(updated, select = false)
        if (_state.value.session?.accountId == accountId) {
            _state.update { it.copy(session = updated, accounts = vault.accounts()) }
        }
    }

    /** A tap on the "Who's watching?" picker. */
    fun chooseSiloProfile(profile: SiloProfile) {
        if (_state.value.siloPicker?.busyProfileId != null) return
        if (profile.hasPin) {
            _state.update { it.copy(siloPin = SiloPinPrompt(profile)) }
            return
        }
        linkPendingProfile(profile, pin = null)
    }

    fun submitSiloPin(pin: String) {
        val prompt = _state.value.siloPin ?: return
        if (prompt.busy) return
        val digits = pin.trim()
        if (digits.isEmpty()) return
        if (_state.value.siloPicker != null) linkPendingProfile(prompt.profile, digits) else switchSiloProfile(prompt.profile, digits)
    }

    fun cancelSiloPin() {
        if (_state.value.siloPin?.busy == true) siloJob?.cancel()
        _state.update {
            it.copy(
                siloPin = null,
                siloPicker = it.siloPicker?.copy(busyProfileId = null),
                household = it.household.copy(switchingTo = null),
            )
        }
    }

    /** "Use a different account": drops the pending Silo sign-in. */
    fun cancelSiloPicker() {
        siloJob?.cancel()
        eveyPending = null
        siloPending?.client?.let(::logOutSiloQuietly)
        siloPending = null
        _state.update { it.copy(siloPicker = null, siloPin = null, busy = false, addAccount = AddAccountState()) }
    }

    fun dismissSiloNotice() {
        _state.update { it.copy(siloNotice = null) }
    }

    /** The Silo sign-in behind this account is gone; sign out so the user can sign in again. */
    fun signInToSiloAgain() {
        _state.update { it.copy(siloNotice = null) }
        if (_state.value.session?.siloLink != null) signOut()
    }

    private fun linkPendingProfile(profile: SiloProfile, pin: String?) {
        if (eveyPending != null) {
            linkEveyProfile(profile, pin)
            return
        }
        val pending = siloPending ?: return
        siloJob?.cancel()
        _state.update {
            it.copy(
                siloPicker = it.siloPicker?.copy(busyProfileId = profile.id, message = null),
                siloPin = it.siloPin?.copy(busy = true, message = null),
            )
        }
        siloJob = viewModelScope.launch {
            runCatching {
                val token = pin?.let { verifiedProfileToken(pending.client, profile, it) }
                SiloHandoff.signIn(
                    context = getApplication(),
                    native = pending.client,
                    account = pending.account,
                    profile = profile,
                    profileToken = token,
                    jellyfinUrl = pending.jellyfinUrl,
                    serverName = pending.serverName,
                    deviceId = vault.deviceId,
                )
            }.onSuccess { session ->
                siloPending = null
                vault.save(session)
                siloClient = session.accountId to pending.client
                activate(session)
            }.onFailure { error ->
                if (error is CancellationException) return@onFailure
                val message = error.message ?: "Silo could not sign this profile in."
                _state.update {
                    if (it.siloPin != null) {
                        it.copy(siloPin = it.siloPin.copy(busy = false, message = message), siloPicker = it.siloPicker?.copy(busyProfileId = null))
                    } else {
                        it.copy(siloPicker = it.siloPicker?.copy(busyProfileId = null, message = message))
                    }
                }
            }
        }
    }

    /** The PIN profile's token, or null when Silo unlocked it without one. */
    private suspend fun verifiedProfileToken(client: SiloAccountClient, profile: SiloProfile, pin: String): String? {
        val result = client.verifyPin(profile.id, pin)
        if (!result.valid) throw ZelefinException.server("That PIN is not right. Try again.")
        return result.profileToken
    }

    /** Reloads the household profiles of a Silo-linked account. */
    fun refreshHousehold() {
        val session = _state.value.session
        if (session?.isEveyServer == true) {
            loadEveyHousehold(session)
            return
        }
        val link = session?.siloLink
        if (session == null || link == null) {
            householdJob?.cancel()
            if (_state.value.household != SiloHousehold()) _state.update { it.copy(household = SiloHousehold()) }
            return
        }
        if (householdJob?.isActive == true) return
        _state.update { it.copy(household = it.household.copy(loading = true)) }
        householdJob = viewModelScope.launch {
            runCatching { siloClientFor(session).profiles() }
                .onSuccess { collection ->
                    if (_state.value.session?.accountId != session.accountId) return@onSuccess
                    _state.update {
                        it.copy(
                            household = it.household.copy(
                                profiles = collection.items,
                                avatarUploadEnabled = collection.avatarUploadEnabled,
                                loading = false,
                                message = null,
                                signInExpired = false,
                            ),
                        )
                    }
                    collection.items.firstOrNull { it.id == link.profileId }?.let { applySiloProfile(session.accountId, it) }
                }
                .onFailure { error ->
                    if (error is CancellationException) throw error
                    if (_state.value.session?.accountId != session.accountId) return@onFailure
                    val expired = error.isSiloSignInExpired()
                    _state.update {
                        it.copy(household = it.household.copy(loading = false, message = error.message, signInExpired = expired))
                    }
                }
        }
    }

    /**
     * Moves this Silo-linked account to another household profile: a fresh Jellyfin session
     * replaces the current one in place, and the old Jellyfin token is ended.
     */
    fun switchSiloProfile(profile: SiloProfile, pin: String? = null) {
        val session = _state.value.session ?: return
        if (session.isEveyServer) {
            switchEveyProfile(session, profile, pin)
            return
        }
        val link = session.siloLink ?: return
        if (profile.id == link.profileId) return
        if (_state.value.household.switchingTo != null) return
        if (profile.hasPin && pin == null) {
            _state.update { it.copy(siloPin = SiloPinPrompt(profile)) }
            return
        }
        siloJob?.cancel()
        _state.update {
            it.copy(
                household = it.household.copy(switchingTo = profile.id, message = null),
                siloPin = it.siloPin?.copy(busy = true, message = null),
            )
        }
        siloJob = viewModelScope.launch {
            runCatching {
                val client = siloClientFor(session)
                val token = pin?.let { verifiedProfileToken(client, profile, it) }
                val info = client.connectInfo()
                val next = SiloHandoff.signIn(
                    context = getApplication(),
                    native = client,
                    account = link.account,
                    profile = profile,
                    profileToken = token,
                    jellyfinUrl = info.requireJellyfinUrl(),
                    serverName = info.serverName ?: session.serverName,
                    deviceId = vault.deviceId,
                )
                client to next
            }.onSuccess { (client, next) ->
                if (_state.value.session?.accountId != session.accountId) return@onSuccess
                sessionSocket.disconnect()
                plugins.unregisterPush(session)
                // The old profile's webhook would keep pushing that profile's alerts to this phone.
                viewModelScope.launch { withContext(NonCancellable) { plugins.removeWebhookAlerts(session, null, client) } }
                vault.replace(session.accountId, next)
                siloClient = next.accountId to client
                activate(next)
                if (next.accessToken != session.accessToken) logOutJellyfinQuietly(session)
            }.onFailure { error ->
                if (error is CancellationException) return@onFailure
                val expired = error.isSiloSignInExpired()
                val message = error.message ?: "Silo could not switch to ${profile.name}."
                _state.update {
                    val pinOpen = it.siloPin != null && !expired
                    it.copy(
                        household = it.household.copy(switchingTo = null, message = message, signInExpired = expired),
                        siloPin = if (pinOpen) it.siloPin?.copy(busy = false, message = message) else null,
                        siloNotice = if (pinOpen) null else SiloNotice("Couldn’t Switch Profile", message, signInAgain = expired),
                    )
                }
            }
        }
    }

    private fun siloClientFor(session: SavedSession): SiloAccountClient {
        val link = session.siloLink ?: throw ZelefinException.missingUser()
        siloClient?.takeIf { it.first == session.accountId }?.let { return it.second }
        val client = SiloAccountClient(link.nativeUrl, link.tokens, ::persistSiloTokens)
        siloClient = session.accountId to client
        return client
    }

    /** Saves a refreshed Silo token pair into whichever saved account held the old one. */
    private fun persistSiloTokens(previous: SiloTokens?, next: SiloTokens) {
        val stale = previous?.refreshToken ?: return
        vault.accounts().filter { it.siloLink?.refreshToken == stale }.forEach { saved ->
            val updated = saved.copy(siloLink = saved.siloLink?.withTokens(next))
            vault.save(updated, select = false)
            if (_state.value.session?.accountId == saved.accountId) {
                _state.update { it.copy(session = updated, accounts = vault.accounts()) }
            }
        }
    }

    /** Keeps the saved profile name and picture in step with Silo. */
    private fun applySiloProfile(accountId: String, profile: SiloProfile) {
        val latest = _state.value.session?.takeIf { it.accountId == accountId } ?: return
        val link = latest.siloLink ?: return
        val updatedLink = link.withProfile(profile)
        _state.update { state ->
            state.copy(household = state.household.copy(profiles = state.household.profiles.map { if (it.id == profile.id) profile else it }))
        }
        if (updatedLink == link && latest.userName == profile.name) return
        val updated = latest.copy(siloLink = updatedLink, userName = profile.name)
        vault.save(updated, select = false)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
    }

    private fun logOutSiloQuietly(client: SiloAccountClient) {
        viewModelScope.launch { runCatching { client.logout() } }
    }

    private fun logOutJellyfinQuietly(session: SavedSession) {
        viewModelScope.launch { runCatching { JellyfinLibrary(getApplication(), session.serverUrl, session.accessToken).logout() } }
    }

    private fun Throwable.isSiloSignInExpired(): Boolean =
        this is ZelefinException && code == ZelefinException.Code.SiloSignInExpired

    fun startQuickConnect(rawUrl: String) {
        quickConnectJob?.cancel()
        _state.update { it.copy(busy = true, message = null) }
        quickConnectJob = viewModelScope.launch {
            runCatching {
                val url = ServerAddress.resolve(rawUrl)
                if (EveyApi.detect(url) != null) {
                    val handshake = EveyApi.quickConnectInitiate(url)
                    _state.update { it.copy(busy = false, quickConnect = handshake, message = null) }
                    val deadline = System.currentTimeMillis() + 5 * 60_000
                    while (System.currentTimeMillis() < deadline) {
                        val login = EveyApi.quickConnectCheck(url, handshake.secret)
                        if (login != null) {
                            _state.update { it.copy(quickConnect = null) }
                            openEveyPicker(url, login)
                            return@runCatching
                        }
                        delay(2000)
                    }
                    throw ZelefinException.quickConnectExpired()
                }
                if (isEmbyAddress(url, required = false)) throw ZelefinException.server(SignInRouting.EmbyAddressMessage)
                val library = JellyfinLibrary(getApplication(), url)
                if (!library.quickConnectEnabled()) throw ZelefinException.quickConnectDisabled()
                val handshake = library.startQuickConnect()
                jellyfin = library
                _state.update { it.copy(busy = false, quickConnect = handshake, message = null) }
                val result = library.waitForQuickConnect(handshake)
                storeJellyfin(
                    url = url,
                    token = result.accessToken.orEmpty(),
                    userId = result.user?.id?.toString().orEmpty(),
                    userName = result.user?.name ?: "Jellyfin",
                    imageTag = result.user?.primaryImageTag,
                    serverName = null,
                    serverVersion = null,
                    isSiloServer = library.detectSiloServer() == true,
                )
                _state.update { it.copy(quickConnect = null, screen = Screen.Library, busy = false) }
                refreshLibrary()
                _state.value.session?.let(::bindSessionSocket)
            }.onFailure { error ->
                if (error is CancellationException) return@onFailure
                _state.update { it.copy(busy = false, quickConnect = null, message = error.message) }
            }
        }
    }

    fun cancelQuickConnect() {
        quickConnectJob?.cancel()
        quickConnectJob = null
        _state.update { it.copy(quickConnect = null, busy = false, message = null) }
    }

    /** Approves a Quick Connect code from another device for the signed-in account. */
    suspend fun authorizeQuickConnect(code: String) {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        if (session.isEveyServer) {
            val trimmed = code.filter { !it.isWhitespace() }
            if (trimmed.isEmpty()) throw ZelefinException.server("Enter the Quick Connect code.")
            (evey ?: throw ZelefinException.missingUser()).authorizeQuickConnect(trimmed)
            return
        }
        if (session.isEmbyServer) throw ZelefinException.server("Quick Connect is a Jellyfin feature.")
        val digits = code.filter { it.isDigit() }
        if (digits.length < 4) throw ZelefinException.server("Enter the Quick Connect code.")
        val library = jellyfinClient()
        if (!library.quickConnectEnabled()) throw ZelefinException.quickConnectDisabled()
        library.authorizeQuickConnect(digits, session.userId)
    }

    /** On cold launch, open the page the user chose as their start page (Home by default). */
    private fun applyStartPage() {
        val start = app.zelefin.client.ui.StartPagePreferences.tab
        if (start == app.zelefin.client.ui.DockTab.Home) return
        val appTab = start.appTab ?: return
        if (!app.zelefin.client.ui.TabPreferences.isShown(start)) return
        selectTab(appTab)
    }

    fun selectTab(tab: AppTab) {
        _state.update { it.copy(tab = tab, screen = Screen.Library) }
        if (tab == AppTab.Movies) loadCatalog(AppTab.Movies)
        if (tab == AppTab.Shows) loadCatalog(AppTab.Shows)
        if (tab == AppTab.Library) {
            _state.update { it.copy(libraryPath = emptyList()) }
            loadLibraryOverview()
        }
        if (tab == AppTab.Search) {
            _state.update { it.copy(searchPath = emptyList()) }
            loadSearchGenres()
        }
        if (tab == AppTab.Collections) ensureBrowseGrid(LibraryRoute.AllCollections)
        if (tab == AppTab.Favorites) ensureBrowseGrid(LibraryRoute.Favorites)
    }

    fun updateSearchTerm(term: String) {
        if (term == _state.value.search.term) return
        searchJob?.cancel()
        val trimmed = term.trim()
        if (trimmed.length < SearchMinimumLength) {
            _state.update { it.copy(search = it.search.copy(term = term, hits = emptyList(), loading = false)) }
            return
        }
        _state.update { it.copy(search = it.search.copy(term = term, loading = true)) }
        searchJob = viewModelScope.launch {
            kotlinx.coroutines.delay(SearchDebounceMillis)
            val result = runCatching { pick({ it.searchHints(trimmed) }, { it.searchHints(userUuid(), trimmed) }, { it.searchHints(trimmed) }) }
            result.exceptionOrNull()?.let { if (it is CancellationException) throw it }
            val hits = result.getOrDefault(emptyList())
            _state.update { state ->
                if (state.search.term.trim() != trimmed) state
                else state.copy(search = state.search.copy(hits = hits, loading = false))
            }
        }
    }

    fun openSearchHit(hit: SearchHit) {
        when (hit.kind) {
            SearchHitKind.Title -> openSearchItem(hit.item)
            SearchHitKind.Person -> openLibraryRoute(LibraryRoute.Person(hit.id, hit.name))
            SearchHitKind.Studio -> openLibraryRoute(LibraryRoute.Studio(hit.id, hit.name))
            SearchHitKind.Genre -> openLibraryRoute(LibraryRoute.Genre(LibraryGenre(hit.id, hit.name)))
        }
    }

    fun openSearchItem(item: MediaItem) {
        val recents = searchHistory.record(item)
        _state.update { it.copy(search = it.search.copy(recents = recents)) }
        openItem(item)
    }

    fun removeRecentSearch(id: String) {
        val recents = searchHistory.remove(id)
        _state.update { it.copy(search = it.search.copy(recents = recents)) }
    }

    fun clearRecentSearches() {
        searchHistory.clear()
        _state.update { it.copy(search = it.search.copy(recents = emptyList())) }
    }

    private fun loadSearchGenres() {
        if (_state.value.search.genres.isNotEmpty()) return
        _state.update { it.copy(search = it.search.copy(genresLoading = true)) }
        viewModelScope.launch {
            val genres = runCatching { pick({ it.genres(limit = 48) }, { it.genres(userUuid(), limit = 48) }, { it.genres(limit = 48) }) }
                .getOrDefault(emptyList()).collapsedGenres().take(24)
            _state.update { it.copy(search = it.search.copy(genres = withGenrePosters(genres), genresLoading = false)) }
        }
    }

    fun openItem(item: MediaItem) {
        val target = if (item.isYouTube && item.kind == MediaKind.Episode) item.id else item.seriesDetailItemId ?: item.id
        val current = _state.value.screen
        val returnTo = when (current) {
            is Screen.Detail -> if (current.id == target) current.returnTo else current
            is Screen.Browse -> current
            else -> Screen.Library
        }
        showDetail(target, returnTo)
    }

    /** Pushes a full list page from a row chevron (iOS `NavigationLink` on section headers). */
    fun openBrowse(page: BrowsePage) {
        val current = _state.value.screen
        if (current is Screen.Player || current is Screen.Settings || current is Screen.Profile || current is Screen.SettingsTopic) return
        _state.update { it.copy(screen = Screen.Browse(page, current), message = null) }
        (page as? BrowsePage.Library)?.let { ensureBrowseGrid(it.route) }
    }

    fun ensureBrowseGrid(route: LibraryRoute) {
        val grid = _state.value.libraryGrids[route]
        if (grid != null && (grid.items.isNotEmpty() || grid.loading)) return
        loadLibraryGrid(route)
    }

    /** Reloads the open title page in place, keeping collection membership. */
    fun refreshDetail() {
        val target = (_state.value.screen as? Screen.Detail)?.id ?: return
        viewModelScope.launch {
            runCatching { loadDetail(target) }
                .onSuccess { fresh ->
                    _state.update { state ->
                        val current = state.detail
                        if ((state.screen as? Screen.Detail)?.id != target) {
                            state
                        } else {
                            state.copy(detail = fresh.copy(collections = current?.takeIf { it.item.id == target }?.collections ?: fresh.collections))
                        }
                    }
                    _state.value.session?.let { saved ->
                        _state.value.detail?.takeIf { it.item.id == target }?.let { snapshots.saveDetail(saved, it) }
                    }
                }
                .onFailure { if (it is CancellationException) throw it }
        }
    }

    /** Other Jellyfin clients this user may control, leaving this phone out (iOS `PlayOnDeviceSheet.targets`). */
    suspend fun remotePlayTargets(): List<RemoteSession> {
        val me = thisDeviceId()
        val sessions = pick({ it.playbackSessions(controllableOnly = true) }, { it.playbackSessions(userUuid()) })
        return sessions.filter { it.canControl && !it.isThisDevice(me) }
    }

    suspend fun playOnRemote(session: RemoteSession, item: MediaItem) {
        pick({ it.playOnSession(session.id, item) }, { it.playOnSession(session.id, item) })
    }

    /** Everyone connected to this server, for Settings → Sessions. */
    suspend fun remoteSessions(): List<RemoteSession> =
        if (_state.value.isEveyServer) eveyLibrary().playbackSessions() else pick({ it.playbackSessions() }, { it.playbackSessions() })

    fun thisDeviceId(): String? = if (_state.value.isEmbyServer) emby?.api?.deviceId else runCatching { jellyfin?.reportedDeviceId }.getOrNull()

    suspend fun sendSessionControl(session: RemoteSession, control: SessionControl) {
        if (_state.value.isEveyServer) return eveyLibrary().sendSessionControl(session, control)
        val userId = _state.value.session?.userId
        pick({ it.sendSessionControl(session, control) }, { it.sendSessionControl(session, control, userId) })
    }

    suspend fun sendSessionMessage(sessionId: String, text: String) {
        if (_state.value.isEveyServer) return eveyLibrary().sendSessionMessage(sessionId, text)
        pick({ it.sendSessionMessage(sessionId, text) }, { it.sendSessionMessage(sessionId, text) })
    }

    /** Evey has no list of rooms; they are joined by code. */
    suspend fun syncPlayGroups(): List<SyncPlayGroup> =
        if (_state.value.isEveyServer) emptyList() else jellyfinClient().syncPlayGroups()

    private var playerSeconds = 0.0

    private fun enterWatchRoom(room: app.zelefin.client.evey.EveyWatchRoom, joined: app.zelefin.client.evey.EveyWatchRoom.Room) {
        room.listener = app.zelefin.client.evey.EveyWatchRoom.Listener { type, seconds, playing ->
            viewModelScope.launch { applyRoomMessage(type, seconds, playing) }
        }
        _state.update { it.copy(syncPlayGroupId = joined.id, syncPlayGroupName = "Room ${joined.code}") }
    }

    private fun applyRoomMessage(type: String, seconds: Double, playing: Boolean?) {
        // Small differences are left alone, so an echo of our own command doesn't stutter playback.
        val apart = kotlin.math.abs(playerSeconds - seconds) > 1.5
        val directives = when (type) {
            "play" -> listOfNotNull(PlayerDirective.Seek(seconds).takeIf { apart }, PlayerDirective.Play)
            "pause" -> listOfNotNull(PlayerDirective.Pause, PlayerDirective.Seek(seconds).takeIf { apart })
            "seek" -> listOfNotNull(PlayerDirective.Seek(seconds).takeIf { apart })
            "state", "resync" -> listOfNotNull(
                PlayerDirective.Seek(seconds).takeIf { apart },
                if (playing == true || type == "resync") PlayerDirective.Play else PlayerDirective.Pause,
            )
            else -> emptyList()
        }
        directives.forEach { _playerDirectives.tryEmit(it) }
    }

    private fun eveyLibrary(): EveyLibrary = evey ?: throw ZelefinException.missingUser()

    /** The plugin screens call Evey directly. */
    fun eveyOrNull(): EveyLibrary? = evey

    suspend fun kidsProfiles() = eveyLibrary().kidsProfiles()
    suspend fun eveyNotificationSettings() = eveyLibrary().notificationSettings()
    suspend fun saveEveyNotificationSettings(settings: app.zelefin.client.evey.EveyNotificationSettings) = eveyLibrary().updateNotificationSettings(settings)
    suspend fun isEveyAdmin() = eveyLibrary().isServerAdmin()
    suspend fun eveyAccountUserId() = eveyLibrary().accountUserId()
    /** Registers or removes this phone after the Notifications switch changes. */
    suspend fun syncEveyPush() {
        val accountId = _state.value.session?.accountId ?: return
        app.zelefin.client.evey.EveyPush.sync(getApplication(), eveyLibrary(), accountId)
    }
    suspend fun scheduleState(profileId: String) = eveyLibrary().scheduleState(profileId)
    suspend fun saveSchedule(profileId: String, schedule: app.zelefin.client.evey.EveySchedule) = eveyLibrary().saveSchedule(profileId, schedule)
    suspend fun unlockSchedule(profileId: String, pin: String) = eveyLibrary().unlockSchedule(profileId, pin)

    /** Joins an Evey room by its code and opens the title it is watching. */
    suspend fun joinWatchRoom(code: String) {
        val library = evey ?: throw ZelefinException.missingUser()
        val joined = library.watchRoom.join(code)
        enterWatchRoom(library.watchRoom, joined)
        val item = library.mediaItem(joined.mediaId) ?: throw ZelefinException.server("This profile can't open what that room is watching.")
        play(item, fromSyncPlay = true)
    }

    /** Creates or joins a group only when needed, then queues the title. Playback opens from the socket queue. */
    suspend fun playInSyncPlay(item: MediaItem, joinGroupId: String?, newGroupName: String?) {
        if (_state.value.isEveyServer) {
            if (joinGroupId != null) {
                joinWatchRoom(joinGroupId)
                return
            }
            val library = evey ?: throw ZelefinException.missingUser()
            val queued = playbackTarget(item)
            enterWatchRoom(library.watchRoom, library.watchRoom.create(queued.id))
            play(queued, fromSyncPlay = true)
            return
        }
        val client = jellyfinClient()
        if (joinGroupId != null) {
            client.syncPlayJoinGroup(joinGroupId)
            val name = runCatching { client.syncPlayGroups().firstOrNull { it.id == joinGroupId }?.name }.getOrNull()
            _state.update { it.copy(syncPlayGroupId = joinGroupId, syncPlayGroupName = name ?: it.syncPlayGroupName) }
        } else if (_state.value.syncPlayGroupId == null) {
            val name = newGroupName?.trim()?.takeIf { it.isNotEmpty() } ?: "${_state.value.session?.userName ?: "Zelefin"}’s group"
            val group = client.syncPlayCreateGroup(name)
            _state.update { it.copy(syncPlayGroupId = group.id, syncPlayGroupName = group.name) }
        }
        val queued = playbackTarget(item)
        client.syncPlaySetQueue(queued)
        play(queued, fromSyncPlay = true)
    }

    suspend fun createSyncPlayGroup(name: String) {
        val group = jellyfinClient().syncPlayCreateGroup(name.trim())
        _state.update { it.copy(syncPlayGroupId = group.id, syncPlayGroupName = group.name) }
    }

    suspend fun joinSyncPlayGroup(group: SyncPlayGroup) {
        jellyfinClient().syncPlayJoinGroup(group.id)
        _state.update { it.copy(syncPlayGroupId = group.id, syncPlayGroupName = group.name) }
    }

    suspend fun leaveSyncPlayGroup() {
        if (_state.value.isEveyServer) evey?.watchRoom?.leave() else jellyfinClient().syncPlayLeaveGroup()
        _state.update { it.copy(syncPlayGroupId = null, syncPlayGroupName = null, syncPlayPlaylistItemId = null) }
    }

    suspend fun refreshMetadata(item: MediaItem) {
        pick({ it.refreshItemMetadata(item.id) }, { it.refreshItemMetadata(item.id) })
        viewModelScope.launch {
            kotlinx.coroutines.delay(4_000)
            refreshDetail()
        }
    }

    /**
     * A title's versions, read from the title itself: Remux lists only stand-ins for an episode's
     * sources in the season's episode list.
     */
    suspend fun versions(item: MediaItem): List<MediaVersion> =
        runCatching { pick({ it.mediaItem(item.id) }, { it.mediaItem(userUuid(), item.id) }, { it.mediaItem(item.id) }) }
            .getOrNull()?.versions ?: item.versions

    suspend fun remoteArtwork(item: MediaItem, kind: RemoteArtworkKind): List<RemoteImageChoice> =
        pick({ it.remoteArtwork(item.id, kind) }, { it.remoteArtwork(item.id, kind) })

    suspend fun applyRemoteArtwork(item: MediaItem, kind: RemoteArtworkKind, choice: RemoteImageChoice) {
        pick({ it.downloadRemoteArtwork(item.id, kind, choice.url) }, { it.downloadRemoteArtwork(item.id, kind, choice.url) })
        refreshDetail()
    }

    /** Deletes the title, leaves its page, and refreshes Home and any open grids. */
    suspend fun deleteFromLibrary(item: MediaItem) {
        pick({ it.deleteLibraryItem(item.id) }, { it.deleteLibraryItem(item.id) })
        val showing = _state.value.screen as? Screen.Detail
        if (showing != null && (showing.id == item.id || _state.value.detail?.item?.id == item.id)) back()
        _state.update { state ->
            state.copy(libraryGrids = state.libraryGrids.mapValues { (_, grid) -> grid.copy(items = grid.items.filterNot { it.id == item.id }) })
        }
        refreshLibrary()
    }

    fun sessionsClient(): JellyfinLibrary? = jellyfin.takeIf { _state.value.hasJellyfinExtras }

    /** Opens the title from a tapped alert (iOS `DeepLinkStore.openLibraryItem`). */
    fun openPushItem(rawId: String) {
        if (_state.value.session == null) return
        val id = ZelefinPush.normalizedItemId(rawId)
        viewModelScope.launch {
            val item = runCatching { loadDetail(id).item }
                .onFailure { if (it is CancellationException) throw it }
                .getOrNull()
            if (item != null) openItem(item) else showDetail(id, Screen.Library)
        }
    }

    fun openProfile() {
        val current = _state.value.screen
        if (current is Screen.Profile || current is Screen.Player) return
        val backTo = if (current is Screen.Settings) current else sheetParent(current)
        _state.update { it.copy(screen = Screen.Profile(backTo), message = null) }
    }

    fun openSettings() = openSheet { Screen.Settings(it) }

    fun openSessions() = openSettingsTopic("sessions")

    fun openSettingsTopic(id: String) {
        val current = _state.value.screen
        if (current is Screen.Player) return
        val backTo = when (current) {
            is Screen.Settings, is Screen.SettingsTopic -> current
            else -> current
        }
        _state.update { it.copy(screen = Screen.SettingsTopic(id, backTo), message = null) }
    }

    fun closePlayer() {
        if (_state.value.syncPlayGroupId != null && !_state.value.isEveyServer) {
            viewModelScope.launch { runCatching { jellyfinClient().syncPlayStop() } }
        }
        if (_state.value.screen is Screen.Player) back()
    }

    fun syncPlayPlayerReady() {
        if (_state.value.isEveyServer) {
            if (_state.value.syncPlayGroupId != null) evey?.watchRoom?.playerIsReady()
            return
        }
        val screen = _state.value.screen as? Screen.Player ?: return
        notifySyncPlayReady(screen.plan.startTimeSeconds)
    }

    fun syncEveryone() {
        val room = evey?.watchRoom ?: return
        _playerDirectives.tryEmit(PlayerDirective.Play)
        room.syncEveryone(playerSeconds)
    }

    fun catchUpWithRoom() {
        evey?.watchRoom?.catchUp()
    }

    fun forwardSyncPlay(directive: PlayerDirective) {
        if (_state.value.syncPlayGroupId == null) return
        if (_state.value.isEveyServer) {
            val room = evey?.watchRoom ?: return
            when (directive) {
                PlayerDirective.Pause -> room.send("pause", playerSeconds)
                PlayerDirective.Play -> room.send("play", playerSeconds)
                is PlayerDirective.Seek -> room.send("seek", directive.seconds)
            }
            return
        }
        viewModelScope.launch {
            runCatching {
                val client = jellyfinClient()
                when (directive) {
                    PlayerDirective.Pause -> client.syncPlayPause()
                    PlayerDirective.Play -> client.syncPlayUnpause()
                    is PlayerDirective.Seek -> {
                        client.syncPlaySeek(directive.seconds)
                        client.syncPlayReady(true, _state.value.syncPlayPlaylistItemId, directive.seconds)
                    }
                }
            }
        }
    }

    fun back() {
        val current = _state.value
        if (current.screen is Screen.Library && current.tab == AppTab.Library && current.libraryPath.isNotEmpty()) {
            _state.update { it.copy(libraryPath = it.libraryPath.dropLast(1), message = null) }
            return
        }
        if (current.screen is Screen.Library && current.tab == AppTab.Search && current.searchPath.isNotEmpty()) {
            _state.update { it.copy(searchPath = it.searchPath.dropLast(1), message = null) }
            return
        }
        val next = when (val screen = current.screen) {
            is Screen.Player -> screen.returnTo
            is Screen.Detail -> screen.returnTo
            is Screen.Browse -> screen.returnTo
            is Screen.Settings -> screen.returnTo
            is Screen.Profile -> screen.returnTo
            is Screen.SettingsTopic -> screen.backTo
            else -> return
        }
        _state.update { it.copy(screen = next, message = null) }
        if (next is Screen.Detail && _state.value.detail?.item?.id != next.id) showDetail(next.id, next.returnTo)
    }

    suspend fun loadPerson(id: String): app.zelefin.core.CreditPerson? {
        val session = _state.value.session ?: return null
        embyClient()?.let { return runCatching { it.person(id) }.getOrNull() }
        if (_state.value.isEveyServer) return runCatching { evey?.person(id) }.getOrNull()
        val userId = runCatching { UUID.fromString(session.userId) }.getOrNull() ?: return null
        return runCatching { jellyfinClient().person(userId, id) }.getOrNull()
    }

    /** A fresh title read drops person tags the cached copy already learned; keep those so the row never blanks. */
    private fun TitleDetail.keepingCastPhotos(from: TitleDetail?): TitleDetail {
        val known = from?.item?.people?.filter { !it.imageTag.isNullOrBlank() }?.associateBy { it.id }.orEmpty()
        if (known.isEmpty()) return this
        val people = item.people.map { person ->
            if (!person.imageTag.isNullOrBlank()) return@map person
            val cached = known[person.id] ?: return@map person
            person.copy(imageTag = cached.imageTag, overview = cached.overview ?: person.overview, birthYear = cached.birthYear ?: person.birthYear)
        }
        return copy(item = item.copy(people = people))
    }

    /** Cast portraits arrive once Jellyfin refreshes each person; swap them into the open title as they land. */
    private suspend fun fillCastPhotos(target: String, people: List<app.zelefin.core.CreditPerson>) {
        val session = _state.value.session ?: return
        if (people.isEmpty()) return
        val onBatch: suspend (List<app.zelefin.core.CreditPerson>) -> Unit = { updated ->
            _state.update { state ->
                val current = state.detail
                if ((state.screen as? Screen.Detail)?.id == target && current?.item?.id == target) {
                    state.copy(detail = current.copy(item = current.item.copy(people = updated)))
                } else {
                    state
                }
            }
            _state.value.detail?.takeIf { it.item.id == target }?.let { snapshots.saveDetail(session, it) }
        }
        embyClient()?.let { library ->
            runCatching { library.peopleWithPhotos(people, onBatch) }
            return
        }
        if (_state.value.isEveyServer) return
        val userId = runCatching { UUID.fromString(session.userId) }.getOrNull() ?: return
        runCatching { jellyfinClient().peopleWithPhotos(userId, people, onBatch) }
    }

    private fun showDetail(target: String, returnTo: Screen) {
        val session = _state.value.session
        val saved = session?.let { snapshots.loadDetail(it, target) }
        saved?.takeIf { it.item.kind == MediaKind.Series }?.let { UnstartedShows.recordCached(it.item.id, it.episodes) }
        val cached = saved ?: ZelefinDownloads.offlineDetail(target)
        _state.update { it.copy(screen = Screen.Detail(target, returnTo), detail = cached, busy = cached == null, message = null) }
        viewModelScope.launch {
            runCatching { loadDetail(target) }
                .onSuccess { fresh ->
                    val detail = fresh.keepingCastPhotos(from = cached)
                    _state.value.session?.let { snapshots.saveDetail(it, detail) }
                    _state.update { state ->
                        val showing = state.screen as? Screen.Detail
                        if (showing?.id == target) state.copy(detail = detail, busy = false) else state
                    }
                    launch { fillCastPhotos(target, detail.item.people) }
                    if ((_state.value.screen as? Screen.Detail)?.id == target) {
                        val collections = runCatching {
                            pick(
                                { it.collectionsContaining(target) },
                                { it.collectionsContaining(UUID.fromString(_state.value.session?.userId), target) },
                                { emptyList() },
                            )
                        }.getOrDefault(emptyList())
                        _state.update { state ->
                            val current = state.detail
                            if ((state.screen as? Screen.Detail)?.id == target && current?.item?.id == target) {
                                state.copy(detail = current.copy(collections = collections))
                            } else {
                                state
                            }
                        }
                        _state.value.session?.let { saved ->
                            _state.value.detail?.takeIf { it.item.id == target }?.let { snapshots.saveDetail(saved, it) }
                        }
                    }
                }
                .onFailure { error ->
                    _state.update { state ->
                        val showing = state.screen as? Screen.Detail
                        if (showing?.id != target) state else state.copy(busy = false, message = if (state.detail == null) error.message else state.message)
                    }
                }
        }
    }

    private fun sheetParent(screen: Screen): Screen = when (screen) {
        is Screen.Settings -> screen.returnTo
        is Screen.Profile -> screen.returnTo
        is Screen.SettingsTopic -> screen.backTo
        else -> screen
    }

    private fun openSheet(sheet: (Screen) -> Screen) {
        val current = _state.value.screen
        if (current is Screen.Settings || current is Screen.Profile || current is Screen.SettingsTopic || current is Screen.Player) return
        _state.update { it.copy(screen = sheet(current), message = null) }
    }

    fun toggleWatched(item: MediaItem) {
        val played = !item.isWatched
        viewModelScope.launch {
            runCatching {
                pick(
                    { if (played) it.markPlayed(item.id) else it.markUnplayed(item.id) },
                    { if (played) it.markPlayed(item.id) else it.markUnplayed(item.id) },
                    { if (played) it.markPlayed(item.id) else it.markUnplayed(item.id) },
                )
            }.onSuccess {
                if (played) UnstartedShows.noteStarted(item) else UnstartedShows.noteUnwatched(item)
                _state.update { state -> state.withItem(item.id) { copy(isPlayed = played) } }
                refreshLibrary()
            }.onFailure { error -> _state.update { it.copy(message = error.message) } }
        }
    }

    fun toggleFavorite(item: MediaItem) {
        val favorite = !item.isFavorite
        viewModelScope.launch {
            runCatching { pick({ it.setFavorite(item.id, favorite) }, { it.setFavorite(item.id, favorite) }, { it.setFavorite(item.id, favorite) }) }.onSuccess {
                _state.update { state -> state.withItem(item.id) { copy(isFavorite = favorite) } }
                refreshLibrary()
            }.onFailure { error -> _state.update { it.copy(message = error.message) } }
        }
    }

    /** Like, then clear. Silo rejects ratings; Emby 4.10 accepts them but stores nothing. */
    fun toggleLike(item: MediaItem) {
        if (!_state.value.hasJellyfinExtras) return
        setLikes(item, if (item.likes == true) null else true)
    }

    /** Dislike, then clear — same pair of actions as iOS TitleUserActions. */
    fun toggleDislike(item: MediaItem) {
        if (!_state.value.hasJellyfinExtras) return
        setLikes(item, if (item.likes == false) null else false)
    }

    private fun setLikes(item: MediaItem, likes: Boolean?) {
        viewModelScope.launch {
            runCatching { jellyfinClient().setLikes(userUuid(), item.id, likes) }
                .onSuccess { _state.update { state -> state.withItem(item.id) { copy(likes = likes) } } }
                .onFailure { error -> _state.update { it.copy(message = error.message) } }
        }
    }

    fun launchOptions(itemId: String): PlaybackLaunchOptions =
        playbackLaunchOptions[itemId] ?: PlaybackLaunchOptions()

    fun updateLaunchOptions(itemId: String, mutate: (PlaybackLaunchOptions) -> PlaybackLaunchOptions) {
        playbackLaunchOptions[itemId] = mutate(launchOptions(itemId))
    }

    fun chooseVersion(itemId: String, mediaSourceId: String) {
        updateLaunchOptions(itemId) { it.chooseVersion(mediaSourceId) }
    }

    suspend fun streamTracks(item: MediaItem, mediaSourceId: String?): Pair<List<LanguageTrack>, List<LanguageTrack>> =
        runCatching {
            pick(
                { it.streamTracks(item.id, mediaSourceId) },
                { it.streamTracks(userUuid(), item.id, mediaSourceId) },
            )
        }.getOrElse { emptyList<LanguageTrack>() to emptyList() }

    fun toggleWatchlist(item: MediaItem) {
        if (_state.value.isSiloServer) return
        val watchlisted = !item.isWatchlisted
        viewModelScope.launch {
            runCatching { pick({ it.setWatchlisted(item.id, watchlisted) }, { it.setWatchlisted(userUuid(), item.id, watchlisted) }, { it.setWatchlisted(item.id, watchlisted) }) }
                .onSuccess {
                    _state.update { state -> state.withItem(item.id) { copy(isWatchlisted = watchlisted) } }
                    if (_state.value.libraryPath.lastOrNull() == LibraryRoute.Watchlist ||
                        _state.value.searchPath.lastOrNull() == LibraryRoute.Watchlist
                    ) {
                        loadLibraryGrid(LibraryRoute.Watchlist, refreshing = true)
                    }
                }
                .onFailure { error -> _state.update { it.copy(message = error.message) } }
        }
    }

    suspend fun pickRandomTitle() {
        runCatching {
            pick({ it.randomTitle() }, { it.randomTitle(userUuid()) }, { it.randomTitle() }) ?: throw ZelefinException.server("Nothing to pick yet.")
        }.onSuccess { openItem(it) }
            .onFailure { error ->
                if (error is CancellationException) throw error
                _state.update { it.copy(message = error.message) }
            }
    }

    suspend fun identifyHits(item: MediaItem) = pick({ it.searchIdentify(item) }, { it.searchIdentify(item) })

    suspend fun applyIdentify(item: MediaItem, hit: app.zelefin.client.jellyfin.RemoteIdentifyHit) {
        pick({ it.applyIdentify(item.id, hit) }, { it.applyIdentify(item.id, hit) })
        refreshDetail()
    }

    suspend fun saveItemMetadata(item: MediaItem, draft: app.zelefin.client.jellyfin.ItemMetadataDraft) {
        pick({ it.updateItemMetadata(item.id, draft) }, { it.updateItemMetadata(userUuid(), item.id, draft) })
        refreshDetail()
    }

    fun downloadRelated(item: MediaItem) {
        viewModelScope.launch {
            runCatching {
                val fromDetail = _state.value.detail
                val episodes = when (item.kind) {
                    MediaKind.Series, MediaKind.Season -> {
                        val loaded = fromDetail?.takeIf {
                            it.item.id == item.id || it.item.id == item.seriesId || it.episodes.any { episode -> episode.id == item.id }
                        } ?: loadDetail(item.seriesId ?: item.id)
                        val all = loaded?.episodes.orEmpty()
                        if (item.kind == MediaKind.Season) all.filter { it.seasonIndex == item.seasonIndex } else all
                    }
                    else -> listOf(item)
                }
                app.zelefin.client.downloads.ZelefinDownloads.startAll(episodes.ifEmpty { listOf(item) })
            }.onFailure { error ->
                if (error is CancellationException) throw error
                _state.update { it.copy(message = error.message) }
            }
        }
    }

    suspend fun loadCollections(itemId: String): CollectionEditor {
        if (_state.value.isEveyServer) return (evey ?: throw ZelefinException.missingUser()).playlistEditor(itemId)
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        if (session.isSiloServer) throw ZelefinException.server("Collections are edited in Silo.")
        return pick({ it.collectionEditor(itemId) }, { it.collectionEditor(UUID.fromString(session.userId), itemId) })
    }

    suspend fun collectionPosterMembers(parentId: String): List<MediaItem> {
        val session = _state.value.session ?: return emptyList()
        return runCatching {
            pick(
                { it.collectionPosterMembers(parentId) },
                { it.collectionPosterMembers(UUID.fromString(session.userId), parentId) },
            )
        }.getOrDefault(emptyList())
    }

    suspend fun setCollectionMember(collectionId: String, itemId: String, member: Boolean) {
        if (_state.value.isEveyServer) {
            evey?.setPlaylistMember(collectionId, itemId, member)
            return
        }
        pick(
            { if (member) it.addToCollection(collectionId, itemId) else it.removeFromCollection(collectionId, itemId) },
            { if (member) it.addToCollection(collectionId, itemId) else it.removeFromCollection(collectionId, itemId) },
        )
    }

    suspend fun createCollection(name: String, itemId: String) {
        if (_state.value.isEveyServer) {
            evey?.createPlaylist(name, itemId)
            return
        }
        pick({ it.createCollection(name, itemId) }, { it.createCollection(name, itemId) })
    }

    /** [bitrateOverride] pins the stream cap (live adaptive steps); null lets Playback settings decide. */
    fun play(item: MediaItem, bitrateOverride: Int? = null, fromSyncPlay: Boolean = false) {
        val returnTo = _state.value.screen.let { if (it is Screen.Player) it.returnTo else it }
        launch("Starting playback…", explain = { missingTitle(it, item) }) {
            val target = resolvePlaybackTarget(item)
            rememberNowPlaying(target)
            if (!fromSyncPlay && _state.value.syncPlayGroupId != null && !_state.value.isSiloServer && !_state.value.isEveyServer) {
                runCatching { jellyfinClient().syncPlaySetQueue(target) }
                    .onFailure { error -> _state.update { it.copy(message = error.message) } }
            }
            _state.value.session?.let { HomeQueueHideStore.remove(getApplication(), target.id, it.userId) }
            when (val local = ZelefinDownloads.localPlayback(target)) {
                is LocalPlayback.Ready -> {
                    ZelefinLog.info("Playback", "Playing \"${target.name}\" from a download")
                    activePlan = null
                    localPlan = local.plan
                    _state.update { it.copy(busy = false, screen = Screen.Player(local.plan, returnTo), message = null) }
                    notifySyncPlayReady(local.plan.startTimeSeconds)
                    return@launch
                }
                LocalPlayback.Missing -> {
                    _state.update { it.copy(busy = false, message = null) }
                    return@launch
                }
                LocalPlayback.None -> Unit
            }
            val appContext = getApplication<Application>()
            // Detail More picks win; otherwise the languages last picked for this show, then
            // Settings → Playback, decide the starting streams and quality.
            val launch = launchOptions(target.id)
            val playing = launch.mediaSourceId?.let { target.copy(mediaSourceId = it) } ?: target
            val remembered = TrackMemory.languages(appContext, _state.value.session?.accountId, playing)
            val qualityOverride = bitrateOverride
                ?: launch.quality?.takeIf { it != PlaybackQuality.Auto }?.bitsPerSecond
            val plan = pick(
                { client ->
                    if (qualityOverride == null) measureConnectionIfUnknown(appContext, client::measureBitrate)
                    client.playback(
                        playing,
                        remembered.audio,
                        remembered.subtitle,
                        preferSdh = PlaybackPreferences.preferSdh(appContext),
                        audioStreamIndex = launch.audioIndex,
                        subtitleStreamIndex = launch.subtitleStreamIndex,
                    ) { sourceBitrate ->
                        qualityOverride ?: streamingCap(appContext, client::measureBitrate, sourceBitrate)
                    }
                },
                { client ->
                    if (qualityOverride == null) measureConnectionIfUnknown(appContext, client::measureBitrate)
                    client.playback(
                        UUID.fromString(_state.value.session?.userId),
                        playing,
                        remembered.audio,
                        remembered.subtitle,
                        preferSdh = PlaybackPreferences.preferSdh(appContext),
                        audioStreamIndex = launch.audioIndex,
                        subtitleStreamIndex = launch.subtitleStreamIndex,
                    ) { sourceBitrate ->
                        qualityOverride ?: streamingCap(appContext, client::measureBitrate, sourceBitrate)
                    }
                },
                { client ->
                    client.playback(
                        playing,
                        audioStreamIndex = launch.audioIndex,
                        subtitleStreamIndex = launch.subtitleStreamIndex,
                        bitrate = qualityOverride ?: JellyfinLibrary.MAX_BITRATE,
                    )
                },
            )
            val reported = PlaybackResumePolicy.reportStartPosition(0.0, plan.startTimeSeconds)
            ZelefinLog.info("Playback", playbackLogLine(plan))
            activePlan = plan
            lastReported = reported
            runCatching { report(plan, reported, paused = false, start = true) }
            val routed = plan.copy(
                streamUrl = ServerRoute.rewrite(plan.streamUrl),
                externalSubtitles = plan.externalSubtitles.map { it.copy(url = ServerRoute.rewrite(it.url)) },
            )
            _state.update { it.copy(busy = false, screen = Screen.Player(routed, returnTo), message = null) }
            notifySyncPlayReady(routed.startTimeSeconds)
        }
    }

    /**
     * Auto on a home server Direct Plays. A guessed cap used to sit under the file bitrate, so
     * Jellyfin answered BitrateExceedsLimit and held PlaybackInfo until the transcode started.
     * That wait is the long pause before the player appears. A measured remote link can still
     * cap, and a quality the user picked still wins.
     */
    private fun streamingCap(context: Context, measure: BitrateMeasure, sourceBitrate: Int?): Int {
        val selected = PlaybackPreferences.selectedQuality(context)
        if (selected == PlaybackQuality.Auto && ServerUrl.isOnLocalNetwork(playbackHost(), localSubnets(context))) {
            return PlaybackQuality.MAX_BITRATE
        }
        viewModelScope.launch {
            runCatching { AdaptiveBitrateStore.refreshIfNeeded(context, measure) }
        }
        return AdaptiveBitrateStore.resolvedBitsPerSecond(context, sourceBitrate)
    }

    /**
     * Off the home network with no recent sample for this network, measure before choosing: with
     * nothing measured Auto Direct Plays the original, which is what froze on a weak hotspot.
     * Costs at most the 4s probe timeout, once per network every 90s.
     */
    private suspend fun measureConnectionIfUnknown(context: Context, measure: BitrateMeasure) {
        if (PlaybackPreferences.selectedQuality(context) != PlaybackQuality.Auto) return
        if (ServerUrl.isOnLocalNetwork(playbackHost(), localSubnets(context))) return
        runCatching { AdaptiveBitrateStore.refreshIfNeeded(context, measure) }
    }

    private fun playbackHost(): String {
        val raw = ServerRoute.activeLocal ?: _state.value.session?.serverUrl.orEmpty()
        return runCatching { java.net.URI(raw).host }.getOrNull().orEmpty()
    }

    /** Ignores reports from a player that is still on screen after the next episode took over. */
    fun playbackProgress(plan: PlaybackPlan, positionSeconds: Double, paused: Boolean) {
        if (isCurrentPlayback(plan)) playbackProgress(positionSeconds, paused)
    }

    fun rememberTrack(item: MediaItem, pick: TrackPick) {
        TrackMemory.remember(getApplication(), _state.value.session?.accountId, item, pick)
    }

    fun playbackStopped(plan: PlaybackPlan, positionSeconds: Double) {
        if (isCurrentPlayback(plan)) playbackStopped(positionSeconds)
    }

    fun playNext(finished: PlaybackPlan, positionSeconds: Double, next: MediaItem) {
        playbackStopped(finished, positionSeconds)
        play(next)
    }

    /** Restarts the same title at the current spot so a subtitle saved from the player shows up. */
    fun reloadPlayback(current: PlaybackPlan, positionSeconds: Double) {
        playbackStopped(current, positionSeconds)
        play(current.item.copy(playbackPosition = positionSeconds))
    }

    /** Restarts the title on another of its versions from the current spot, with that file's default tracks. */
    fun switchVersion(current: PlaybackPlan, positionSeconds: Double, versionId: String) {
        if (versionId == current.mediaSourceId || localPlan != null) return
        ZelefinLog.info("Playback", "Switching \"${current.item.name}\" to another version at ${positionSeconds.toInt()}s")
        playbackStopped(current, positionSeconds)
        play(current.item.copy(playbackPosition = positionSeconds, mediaSourceId = versionId))
    }

    /**
     * The player lost the stream ("Source error"). Ask which server address answers right now,
     * then open a new playback session from the same spot. Reusing the dead URL does not.
     */
    fun recoverPlayback(current: PlaybackPlan, positionSeconds: Double) {
        ZelefinLog.warning("Playback", "The stream for \"${current.item.name}\" was lost at ${positionSeconds.toInt()}s; finding the server again")
        playbackStopped(current, positionSeconds)
        val item = current.item.copy(playbackPosition = positionSeconds)
        routeJob?.cancel()
        viewModelScope.launch {
            refreshRouteNow()
            play(item)
        }
    }

    /** Live adaptive bitrate: re-requests the same title at [bitsPerSecond] from the current spot. */
    fun reloadPlaybackAtBitrate(current: PlaybackPlan, positionSeconds: Double, bitsPerSecond: Int) {
        if (!isCurrentPlayback(current) || localPlan != null) return
        ZelefinLog.info("Playback", "Changing quality to ${bitsPerSecond / 1_000_000.0} Mbps for the connection")
        playbackStopped(current, positionSeconds)
        play(current.item.copy(playbackPosition = positionSeconds), bitrateOverride = bitsPerSecond)
    }

    /** Player More → Quality. Persists the pick and restarts the stream at the current spot (same as iOS). */
    fun changePlaybackQuality(current: PlaybackPlan, positionSeconds: Double, quality: PlaybackQuality) {
        val context = getApplication<Application>()
        val previous = PlaybackPreferences.selectedQuality(context)
        PlaybackPreferences.setSelectedQuality(context, quality)
        if (quality == previous || current.streamUrl.startsWith("file:") || localPlan != null) return
        if (!isCurrentPlayback(current)) return
        ZelefinLog.info("Playback", "Changing quality to ${quality.title} at ${positionSeconds.toInt()}s")
        playbackStopped(current, positionSeconds)
        val item = current.item.copy(playbackPosition = positionSeconds)
        if (quality == PlaybackQuality.Auto) {
            play(item)
        } else {
            play(item, bitrateOverride = quality.bitsPerSecond)
        }
    }

    /**
     * Theme song and video for a title page, when the user turned them on in Settings → Playback
     * and the server has them. Silo serves theme songs only.
     */
    suspend fun themeMedia(itemId: String): ThemeMedia? {
        val context = getApplication<Application>()
        if (!PlaybackPreferences.themeSongs(context) && !PlaybackPreferences.themeVideos(context)) return null
        val session = _state.value.session ?: return null
        val media = runCatching {
            pick({ it.themeMedia(itemId) }, { it.themeMedia(itemId, UUID.fromString(session.userId)) })
        }.getOrNull() ?: return null
        val videoUrl = media.videoUrl?.takeIf { PlaybackPreferences.themeVideos(context) }?.let { ServerRoute.rewrite(it) }
        // As in Jellyfin, a theme video is preferred and the song does not play alongside it.
        val songUrl = media.songUrl?.takeIf { videoUrl == null && PlaybackPreferences.themeSongs(context) }
            ?.let { ServerRoute.rewrite(it) }
        return ThemeMedia(
            songUrl = songUrl,
            videoUrl = videoUrl,
            videoSound = PlaybackPreferences.themeVideoSound(context),
        ).takeIf { !it.isEmpty }
    }

    /** Settings → Playback → Test Connection. Throws with the iOS copy when nothing downloads. */
    suspend fun testConnection(): BitrateProbeResult {
        val session = _state.value.session ?: throw ZelefinException.server("Sign in to test this connection.")
        val transport = NetworkPathSnapshot.current(getApplication()).transport
        val size = AdaptiveBitratePolicy.SETTINGS_SAMPLE_BYTES
        val timeout = AdaptiveBitratePolicy.SETTINGS_PROBE_TIMEOUT_MILLIS
        val result = pick({ it.measureBitrate(size, timeout, transport) }, { it.measureBitrate(size, timeout, transport) }) ?: throw ZelefinException.server(
            "Zelefin could not download the demo file from this server. Check the connection and try again.",
        )
        AdaptiveBitrateStore.record(result, NetworkPathSnapshot.current(getApplication()))
        return result
    }

    /** Stores the language picks and mirrors them into the user's server configuration. */
    fun applyPlaybackLanguages(audioCode: String, subtitleCode: String) {
        val appContext = getApplication<Application>()
        PlaybackPreferences.setAudioLanguage(appContext, audioCode)
        PlaybackPreferences.setSubtitleLanguage(appContext, subtitleCode)
        val session = _state.value.session ?: return
        viewModelScope.launch {
            runCatching {
                pick(
                    { it.applyPlaybackLanguages(audioCode, subtitleCode) },
                    { it.applyPlaybackLanguages(UUID.fromString(session.userId), audioCode, subtitleCode) },
                )
            }
        }
    }

    /** Admin-only: starts a scan of every library. */
    suspend fun scanLibraries() {
        val session = _state.value.session
        if (session == null || !session.hasServerTools) throw ZelefinException.server("Sign in to a Jellyfin or Emby server to scan its libraries.")
        pick({ it.scanLibraries() }, { it.scanLibraries() })
    }

    suspend fun activityLog() = pick({ it.activityLog() }, { it.activityLog() })
    suspend fun serverBackups() = jellyfinClient().serverBackups()
    suspend fun createServerBackup() = jellyfinClient().createServerBackup()
    suspend fun restoreServerBackup(backup: app.zelefin.client.jellyfin.ServerBackup) = jellyfinClient().restoreServerBackup(backup)
    suspend fun serverBranding() = pick({ it.serverBranding() }, { it.serverBranding() })
    suspend fun updateServerBranding(branding: app.zelefin.client.jellyfin.ServerBranding) = jellyfinClient().updateServerBranding(branding)
    suspend fun uploadSplashscreen(jpeg: ByteArray) = jellyfinClient().uploadSplashscreen(jpeg)
    suspend fun deleteSplashscreen() = jellyfinClient().deleteSplashscreen()
    suspend fun scheduledTasks() = pick({ it.scheduledTasks() }, { it.scheduledTasks() })
    suspend fun startScheduledTask(id: String) {
        pick({ it.startScheduledTask(id) }, { it.startScheduledTask(id) })
    }
    suspend fun stopScheduledTask(id: String) {
        pick({ it.stopScheduledTask(id) }, { it.stopScheduledTask(id) })
    }
    suspend fun adminUsers() = pick({ it.adminUsers() }, { it.adminUsers() })
    suspend fun adminUser(id: String) = pick({ it.adminUser(id) }, { it.adminUser(id) })
    suspend fun adminMediaFolders() = pick({ it.adminMediaFolders() }, { it.adminMediaFolders() })
    suspend fun parentalRatings() = pick({ it.parentalRatings() }, { it.parentalRatings() })
    suspend fun updateUserPolicy(userId: String, draft: UserPolicyDraft) {
        pick({ it.updateUserPolicy(userId, draft) }, { it.updateUserPolicy(userId, draft) })
    }
    suspend fun renameUser(account: app.zelefin.client.jellyfin.ServerUserAccount, name: String) {
        pick({ it.renameUser(account, name) }, { it.renameUser(account, name) })
        val session = _state.value.session ?: return
        if (session.userId == account.id) {
            val updated = session.copy(userName = name.trim())
            vault.save(updated)
            _state.update { it.copy(session = updated, accounts = vault.accounts()) }
        }
    }
    suspend fun resetUserPassword(userId: String) {
        pick({ it.resetUserPassword(userId) }, { it.resetUserPassword(userId) })
    }
    suspend fun setUserPassword(userId: String, password: String) {
        pick({ it.setUserPassword(userId, password) }, { it.setUserPassword(userId, password) })
    }
    suspend fun deleteUserImage(userId: String) {
        pick({ it.deleteUserImage(userId) }, { it.deleteUserImage(userId) })
        refreshEditedUserPhoto(userId, null)
    }
    suspend fun uploadUserPhoto(userId: String, uri: Uri) {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        val jpeg = AccountPhoto.jpeg(getApplication(), uri)
        AccountPhoto.upload(session, jpeg, userId)
        val tag = if (userId == session.userId) AccountPhoto.imageTag(session) else adminUser(userId).primaryImageTag
        refreshEditedUserPhoto(userId, tag)
    }

    private fun refreshEditedUserPhoto(userId: String, tag: String?) {
        val session = _state.value.session ?: return
        if (session.userId != userId) return
        val updated = session.copy(userImageTag = tag ?: session.userImageTag)
        vault.save(updated)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
    }

    suspend fun jellyfinPlaybackPreferences(): JellyfinPlaybackPreferences {
        if (_state.value.session == null) throw ZelefinException.server("Sign in to change these settings.")
        return pick({ it.playbackPreferences() }, { it.playbackPreferences() }, { it.playbackPreferences() })
    }

    /**
     * Jellyfin picks the starting streams from these, so the device-side language picks step
     * aside; otherwise an older local pick would override what the user just chose.
     */
    suspend fun saveJellyfinPlaybackPreferences(preferences: JellyfinPlaybackPreferences) {
        val session = _state.value.session ?: throw ZelefinException.server("Sign in to change these settings.")
        pick(
            { it.savePlaybackPreferences(preferences) },
            { it.savePlaybackPreferences(UUID.fromString(session.userId), preferences) },
            { it.savePlaybackPreferences(preferences) },
        )
        val appContext = getApplication<Application>()
        PlaybackPreferences.setAudioLanguage(appContext, PlaybackPreferences.AUTOMATIC)
        PlaybackPreferences.setSubtitleLanguage(appContext, PlaybackPreferences.AUTOMATIC)
    }

    suspend fun nextEpisode(item: MediaItem): MediaItem? {
        if (item.kind != MediaKind.Episode) return null
        val seriesId = item.seriesDetailItemId ?: return null
        val episodes = MediaItem.orderedEpisodes(runCatching { loadDetail(seriesId).episodes }.getOrDefault(emptyList()))
        val index = episodes.indexOfFirst { it.id == item.id }
        if (index >= 0) return episodes.getOrNull(index + 1)
        val season = item.seasonIndex ?: return null
        val episode = item.episodeIndex ?: return null
        return episodes.firstOrNull { candidate ->
            val candidateSeason = candidate.seasonIndex ?: Int.MIN_VALUE
            val candidateEpisode = candidate.episodeIndex ?: Int.MIN_VALUE
            candidateSeason > season || (candidateSeason == season && candidateEpisode > episode)
        }
    }

    private fun isCurrentPlayback(plan: PlaybackPlan): Boolean {
        localPlan?.let { return it.item.id == plan.item.id }
        val active = activePlan ?: return false
        return active.item.id == plan.item.id && active.playSessionId == plan.playSessionId
    }

    fun playbackProgress(positionSeconds: Double, paused: Boolean) {
        playerPaused = paused
        playerSeconds = positionSeconds
        val plan = activePlan ?: return
        if (!paused && kotlin.math.abs(positionSeconds - lastReported) < 10) return
        lastReported = positionSeconds
        viewModelScope.launch {
            runCatching { report(plan, positionSeconds, paused, start = false) }
        }
    }

    fun playbackStopped(positionSeconds: Double) {
        (localPlan ?: activePlan)?.item?.id?.let { noteNowPlayingPosition(it, positionSeconds) }
        if (positionSeconds > 0) (localPlan ?: activePlan)?.item?.let(UnstartedShows::noteStarted)
        localPlan?.let { local ->
            localPlan = null
            ZelefinDownloads.updatePosition(local.item.id, positionSeconds)
            return
        }
        val plan = activePlan ?: return
        activePlan = null
        eveyHeartbeat?.cancel()
        viewModelScope.launch {
            runCatching {
                pick({ it.reportStop(plan, positionSeconds) }, { it.reportStop(plan, positionSeconds) }, { it.reportStop(plan, positionSeconds) })
            }
        }
    }

    /**
     * Watch history for the Stats page. Empty when the server can't list it. [onPartial] gets something to show
     * before the full answer is in: the last saved stats, or on a first load the history without cast lists.
     */
    suspend fun loadWatchHistory(onPartial: (Pair<List<WatchRecord>, WatchLibraryTotals>) -> Unit): Pair<List<WatchRecord>, WatchLibraryTotals> {
        // The Library page and the Stats page both ask; reuse one load for ten minutes per user.
        val session = _state.value.session
        val key = session?.userId.orEmpty()
        watchHistoryCache?.let { (cachedKey, at, value) ->
            if (cachedKey == key && System.currentTimeMillis() - at < 600_000L && value.first.isNotEmpty()) return value
        }
        val name = java.security.MessageDigest.getInstance("SHA-256").digest("${session?.serverUrl}|$key".toByteArray())
            .joinToString("") { "%02x".format(it) }
        val file = java.io.File(getApplication<Application>().cacheDir, "watch-stats-$name.json")
        fun totals(): WatchLibraryTotals {
            val counts = _state.value.libraryOverview.counts
            return WatchLibraryTotals(
                movies = counts?.movies ?: 0,
                shows = counts?.shows ?: 0,
                episodes = counts?.episodes ?: 0,
                inProgress = _state.value.home.continueWatching.size,
            )
        }
        suspend fun history(people: Boolean) =
            pick({ it.watchHistory(people) }, { it.watchHistory(userUuid(), people) }, { it.watchHistory() })
        // A failed or interrupted load must never look like "no history": keep the last good answer, else let it fail.
        var shown = watchHistoryCache?.takeIf { it.first == key }?.third ?: withContext(Dispatchers.IO) {
            runCatching { kotlinx.serialization.json.Json.decodeFromString<SavedWatchStats>(file.readText()) }
                .getOrNull()?.let { it.records to it.totals }
        }
        shown?.let(onPartial)
        val records = try {
            if (shown == null) {
                shown = (history(people = false) to totals()).also(onPartial)
            }
            history(people = true)
        } catch (e: kotlin.coroutines.cancellation.CancellationException) {
            throw e
        } catch (e: Exception) {
            shown?.let { return it }
            throw e
        }
        val result = records to totals()
        watchHistoryCache = Triple(key, System.currentTimeMillis(), result)
        withContext(Dispatchers.IO) {
            runCatching { file.writeText(kotlinx.serialization.json.Json.encodeToString(SavedWatchStats(result.first, result.second))) }
        }
        return result
    }

    @kotlinx.serialization.Serializable
    private data class SavedWatchStats(val records: List<WatchRecord>, val totals: WatchLibraryTotals)

    private var watchHistoryCache: Triple<String, Long, Pair<List<WatchRecord>, WatchLibraryTotals>>? = null

    /** Movie, show, and episode totals. Called when the app returns to the foreground. */
    fun refreshLibraryStats() {
        if (_state.value.session == null) return
        viewModelScope.launch {
            val counts = runCatching { jellyfinServerCounts(_state.value.libraries) }.getOrNull()
            if (counts != null) _state.update { it.copy(libraryOverview = it.libraryOverview.copy(counts = counts)) }
            if (_state.value.libraries.isNotEmpty()) loadRoomDetails(onlyMissing = false)
        }
    }

    fun refreshLibrary() {
        plugins.ensureDetected()
        viewModelScope.launch { reloadHome() }
    }

    /** iOS `refreshMissingMetadata`: pull home again so anything not saved on this device is filled in. */
    suspend fun refreshMissingMetadata() {
        plugins.ensureDetected()
        reloadHome()
    }

    /** `folder` is a snapshot directory name, or null to drop home, catalogs, and title details. */
    fun clearMetadataCache(folder: String?) {
        snapshots.clear(folder)
    }

    private suspend fun reloadHome() {
        val session = _state.value.session
        val cached = if (_state.value.home == HomeFeed()) {
            session?.let { withContext(Dispatchers.IO) { snapshots.loadHome(it) } }
        } else {
            null
        }
        _state.update {
            it.copy(
                homeRefreshing = true,
                home = cached?.first?.let(::visibleHome) ?: it.home,
                libraries = if (cached != null && it.libraries.isEmpty()) cached.second else it.libraries,
            )
        }
        runCatching { currentHome() }
            .onSuccess { feed ->
                _state.update { it.copy(home = feed, homeRefreshing = false, message = null) }
                _state.value.session?.let { snapshots.saveHome(it, feed, _state.value.libraries) }
                refreshLibraryStats()
            }
            .onFailure { error -> _state.update { it.copy(homeRefreshing = false, message = error.message) } }
    }

    /** Signs out the current account only; like iOS, the next saved account takes over. */
    fun signOut() {
        ZelefinLog.info("Session", "Signed out")
        val current = _state.value.session
        sessionSocket.disconnect()
        embySocket.disconnect()
        current?.let(::endAccountSession)
        current?.let { accountPins.remove(it.accountId) }
        val remaining = if (current != null) vault.remove(current.accountId) else null
        if (current == null) vault.clear()
        if (remaining != null) {
            activate(remaining)
            return
        }
        jellyfin = null
        emby = null
        evey = null
        eveyPending = null
        householdJob?.cancel()
        plugins.reset()
        routeJob?.cancel()
        ServerRoute.set(null, null)
        _state.update {
            ZelefinUiState(
                gatewayId = it.gatewayId,
                gatewaySecret = it.gatewaySecret,
                libraryLayout = it.libraryLayout,
                search = LibrarySearchState(recents = searchHistory.load()),
            )
        }
    }

    fun switchAccount(account: SavedSession) {
        if (_state.value.session?.accountId == account.accountId) return
        val saved = vault.accounts().firstOrNull { it.accountId == account.accountId } ?: account
        if (accountPins.hasPin(saved.accountId)) {
            val open = _state.value.accountPin
            if (open?.account?.accountId == saved.accountId) return
            _state.update { it.copy(accountPin = AccountPinPrompt(saved)) }
            return
        }
        _state.update { it.copy(accountPin = null) }
        vault.save(saved, select = true)
        activate(saved)
    }

    fun submitAccountPin(pin: String) {
        val prompt = _state.value.accountPin ?: return
        if (accountPins.verify(pin, prompt.account.accountId)) {
            _state.update { it.copy(accountPin = null) }
            vault.save(prompt.account, select = true)
            activate(prompt.account)
            return
        }
        _state.update {
            it.copy(accountPin = prompt.copy(message = "That PIN is incorrect.", attempt = prompt.attempt + 1))
        }
    }

    fun cancelAccountPin() {
        _state.update { it.copy(accountPin = null) }
    }

    fun accountHasPin(accountId: String): Boolean = accountPins.hasPin(accountId)

    fun accountBiometricsEnabled(accountId: String): Boolean = accountPins.biometricsEnabled(accountId)

    fun setAccountBiometrics(enabled: Boolean) {
        val id = _state.value.session?.accountId ?: return
        accountPins.setBiometricsEnabled(enabled, id)
    }

    /** Face or fingerprint already proved this is the device owner, so the PIN prompt can close. */
    fun unlockAccountWithBiometrics() {
        val prompt = _state.value.accountPin ?: return
        if (!accountPins.biometricsEnabled(prompt.account.accountId)) return
        _state.update { it.copy(accountPin = null) }
        vault.save(prompt.account, select = true)
        activate(prompt.account)
    }

    /** Profile → account overview. Parental-rating names load only for administrators. */
    suspend fun profileAccountOverview(): ProfileAccountOverview {
        val libraries = _state.value.libraries
        return pick(
            { emby ->
                val user = emby.signedInUser()
                ProfileAccountOverview.fromEmby(user, libraries, ratingNames(ProfileAccountOverview.embyIsAdministrator(user)))
            },
            { jellyfin ->
                val user = jellyfin.currentUser()
                ProfileAccountOverview.fromJellyfin(user, libraries, ratingNames(user.policy?.isAdministrator == true))
            },
            { ProfileAccountOverview.fromEmby(kotlinx.serialization.json.JsonObject(emptyMap()), libraries, emptyMap()) },
        )
    }

    private suspend fun ratingNames(admin: Boolean): Map<Int, String> {
        if (!admin) return emptyMap()
        return runCatching { parentalRatings() }.getOrDefault(emptyList())
            .mapNotNull { choice -> choice.value?.let { it to choice.name } }
            .toMap()
    }

    fun setAccountPin(pin: String) {
        val id = _state.value.session?.accountId
            ?: throw ZelefinException.server("Sign in to create an account PIN.")
        accountPins.setPin(pin, id)
    }

    fun removeAccountPin() {
        val id = _state.value.session?.accountId ?: return
        accountPins.remove(id)
    }

    fun verifyAccountPin(accountId: String, pin: String): Boolean = accountPins.verify(pin, accountId)

    fun removeAccount(account: SavedSession) {
        if (_state.value.session?.accountId == account.accountId) {
            signOut()
            return
        }
        endAccountSession(account)
        accountPins.remove(account.accountId)
        vault.remove(account.accountId)
        _state.update { it.copy(accounts = vault.accounts()) }
    }

    /**
     * An account leaving this phone takes its notifications with it: the Zelefin plugin forgets the
     * device, Emby and Silo lose their webhooks, and only then does Silo sign out, since deleting a
     * Silo webhook needs that sign-in.
     */
    private fun endAccountSession(account: SavedSession) {
        plugins.unregisterPush(account)
        val eveyLeaving = if (account.isEveyServer) evey ?: makeEvey(account) else null
        val link = account.siloLink
        val cached = siloClient?.takeIf { it.first == account.accountId }?.second
        if (cached != null) siloClient = null
        val silo = link?.let { cached ?: SiloAccountClient(it.nativeUrl, it.tokens) }
        val embyLibrary = if (account.isEmbyServer) {
            EmbyLibrary(getApplication(), account.serverUrl, account.accessToken, account.userId)
        } else {
            null
        }
        viewModelScope.launch {
            withContext(NonCancellable) {
                eveyLeaving?.let { app.zelefin.client.evey.EveyPush.remove(getApplication(), it, account.accountId) }
                plugins.removeWebhookAlerts(account, embyLibrary, silo)
                silo?.let { runCatching { it.logout() } }
            }
        }
    }

    fun resetAddAccount() {
        addAccountJob?.cancel()
        addAccountJob = null
        _state.update { it.copy(addAccount = AddAccountState()) }
    }

    /** Signs in another user without dropping the current one (iOS `AddAccountView`). */
    fun addAccount(rawUrl: String, username: String, password: String) {
        _state.update { it.copy(addAccount = AddAccountState(busy = true)) }
        addAccountJob?.cancel()
        addAccountJob = viewModelScope.launch {
            runCatching {
                val url = ServerAddress.resolve(rawUrl)
                val name = username.trim()
                if (name.isEmpty()) throw ZelefinException.server("Enter a username.")
                if (isSiloSignIn(url, name)) {
                    openSiloPicker(url, name, password)
                    _state.update { it.copy(addAccount = AddAccountState(added = true)) }
                    return@runCatching
                }
                if (_state.value.isEveyServer || EveyApi.detect(url) != null) {
                    openEveyPicker(url, name, password)
                    _state.update { it.copy(addAccount = AddAccountState(added = true)) }
                    return@runCatching
                }
                if (isEmbyAddress(url, required = false)) {
                    val library = EmbyLibrary(getApplication(), url)
                    val session = embySession(url, library, library.login(name, password), name)
                    vault.save(session)
                    activate(session)
                    _state.update { it.copy(addAccount = AddAccountState(added = true)) }
                    return@runCatching
                }
                val library = JellyfinLibrary(getApplication(), url)
                addJellyfinUser(url, library, library.login(name, password), name)
            }.onFailure { error ->
                if (error is CancellationException) throw error
                _state.update { it.copy(addAccount = it.addAccount.copy(busy = false, message = error.message ?: "Something went wrong.")) }
            }
        }
    }

    private suspend fun addJellyfinUser(url: String, library: JellyfinLibrary, result: org.jellyfin.sdk.model.api.AuthenticationResult, fallbackName: String) {
        val user = result.user ?: throw ZelefinException.missingUser()
        val isSilo = library.detectSiloServer() == true
        val session = SavedSession(
            serverUrl = url,
            accessToken = result.accessToken.orEmpty(),
            userId = user.id.toString(),
            userName = SavedSession.displayName(user.name ?: fallbackName, isSilo),
            deviceId = vault.deviceId,
            userImageTag = user.primaryImageTag,
            serverName = user.serverName,
            isSiloServer = isSilo,
        )
        vault.save(session)
        activate(session)
        _state.update { it.copy(addAccount = AddAccountState(added = true)) }
    }

    /** Whether the signed-in server lets a new user sign in here with a code approved on another device. */
    suspend fun canAddUserWithQuickConnect(): Boolean {
        val session = _state.value.session ?: return false
        if (_state.value.isSiloServer || session.isEmbyServer) return false
        if (session.isEveyServer) return true
        return runCatching { jellyfinClient().quickConnectEnabled() }.getOrDefault(false)
    }

    /** Add User by Quick Connect: shows a code and waits for the new user to approve it where they are signed in. */
    fun addAccountWithQuickConnect() {
        val current = _state.value.session ?: return
        addAccountJob?.cancel()
        _state.update { it.copy(addAccount = AddAccountState(busy = true, quickConnect = true)) }
        addAccountJob = viewModelScope.launch {
            runCatching {
                val url = current.serverUrl
                if (current.isEveyServer) {
                    val handshake = EveyApi.quickConnectInitiate(url)
                    _state.update { it.copy(addAccount = it.addAccount.copy(code = handshake.code)) }
                    val deadline = System.currentTimeMillis() + 5 * 60_000
                    while (System.currentTimeMillis() < deadline) {
                        val login = EveyApi.quickConnectCheck(url, handshake.secret)
                        if (login != null) {
                            openEveyPicker(url, login)
                            _state.update { it.copy(addAccount = AddAccountState(added = true)) }
                            return@runCatching
                        }
                        delay(2000)
                    }
                    throw ZelefinException.quickConnectExpired()
                }
                // A library of its own: the signed-in one stays as it is until the new user is in.
                val library = JellyfinLibrary(getApplication(), url)
                val handshake = library.startQuickConnect()
                _state.update { it.copy(addAccount = it.addAccount.copy(code = handshake.code)) }
                addJellyfinUser(url, library, library.waitForQuickConnect(handshake), "Jellyfin")
            }.onFailure { error ->
                if (error is CancellationException) throw error
                _state.update { it.copy(addAccount = AddAccountState(message = error.message ?: "Something went wrong.")) }
            }
        }
    }

    /** Makes [session] the live account: fresh clients, plugin detection, and that account's cached home. */
    private fun activate(session: SavedSession) {
        val previousId = _state.value.session?.accountId
        val revision = if (previousId != null && previousId != session.accountId) {
            _state.value.avatarRevision + 1
        } else {
            _state.value.avatarRevision
        }
        quickConnectJob?.cancel()
        movieCatalogJob?.cancel()
        showCatalogJob?.cancel()
        overviewJob?.cancel()
        overviewLoadedFor = null
        searchJob?.cancel()
        gridJobs.values.forEach(Job::cancel)
        gridJobs.clear()
        activePlan = null
        householdJob?.cancel()
        if (siloClient?.first != session.accountId) siloClient = null
        plugins.reset()
        restore(session)
        _state.update {
            ZelefinUiState(
                screen = Screen.Library,
                session = session,
                accounts = vault.accounts(),
                gatewayId = it.gatewayId,
                gatewaySecret = it.gatewaySecret,
                libraryLayout = it.libraryLayout,
                search = LibrarySearchState(recents = searchHistory.load()),
                localServerUrl = it.localServerUrl.takeIf { _ -> it.session?.serverUrl == session.serverUrl },
                avatarRevision = revision,
            )
        }
        refreshRoute()
        viewModelScope.launch {
            applyCachedSnapshots(session)
            refreshLibrary()
        }
        bindSessionSocket(session)
        refreshHousehold()
    }

    /** Uploads a new profile picture (to Silo for a Silo-linked account) and saves it so every avatar reloads. */
    suspend fun updateProfilePhoto(uri: Uri) {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        session.siloLink?.let { link ->
            val jpeg = AccountPhoto.jpeg(getApplication(), uri)
            val profile = siloClientFor(session).uploadAvatar(link.profileId, link.profileToken, jpeg)
            applySiloProfile(session.accountId, profile)
            return
        }
        if (session.isEveyServer) {
            val jpeg = AccountPhoto.jpeg(getApplication(), uri)
            val library = evey ?: throw ZelefinException.missingUser()
            library.api.uploadAvatar(session.userId, jpeg)
            _state.update { it.copy(avatarRevision = it.avatarRevision + 1) }
            refreshHousehold()
            return
        }
        if (session.isSiloServer) throw ZelefinException.server("Change your profile picture in Silo.")
        val jpeg = AccountPhoto.jpeg(getApplication(), uri)
        AccountPhoto.upload(session, jpeg)
        val tag = AccountPhoto.imageTag(session)
        val latest = _state.value.session?.takeIf { it.accountId == session.accountId } ?: return
        val updated = latest.copy(userImageTag = tag ?: latest.userImageTag)
        vault.save(updated)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
    }

    suspend fun changePassword(current: String, new: String) {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        if (current.isBlank() || new.isBlank()) throw ZelefinException.server("Enter your current password and a new password.")
        if (session.isSiloServer) throw ZelefinException.server("Change your password in Silo.")
        pick({ it.changeEmbyPassword(current, new) }, { it.changeOwnPassword(session.userId, current, new) })
    }

    /** Gives the current Silo profile one of Silo's premade avatars. */
    suspend fun chooseSiloAvatarPreset(preset: SiloAvatarPreset) {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        val link = session.siloLink ?: throw ZelefinException.server("Premade pictures need a Silo sign-in.")
        val profile = siloClientFor(session).setAvatarPreset(link.profileId, link.profileToken, preset.id)
        applySiloProfile(session.accountId, profile)
    }

    /** The signed-in Silo profile, freshest copy first. */
    fun currentSiloProfile(): SiloProfile? {
        val link = _state.value.session?.siloLink ?: return null
        return _state.value.household.profiles.firstOrNull { it.id == link.profileId } ?: link.profile
    }

    suspend fun removeProfilePhoto() {
        val session = _state.value.session ?: throw ZelefinException.missingUser()
        session.siloLink?.let { link ->
            val current = currentSiloProfile() ?: link.profile
            val client = siloClientFor(session)
            if (current.avatarSource == "preset") {
                applySiloProfile(session.accountId, client.setAvatarPreset(link.profileId, link.profileToken, presetId = null))
            } else {
                client.deleteAvatar(link.profileId, link.profileToken)
                applySiloProfile(session.accountId, current.copy(avatarUrl = null, avatar = null, avatarSource = "none"))
            }
            return
        }
        if (session.isSiloServer) throw ZelefinException.server("Change your profile picture in Silo.")
        pick({ it.deleteUserImage(session.userId) }, { it.deleteUserImage(session.userId) })
        val latest = _state.value.session?.takeIf { it.accountId == session.accountId } ?: return
        val updated = latest.copy(userImageTag = null)
        vault.save(updated)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
    }

    fun homeNetwork(): HomeNetworkProfile =
        _state.value.session?.let { homeNetworks.load(it.accountId) } ?: HomeNetworkProfile()

    /**
     * Name, product, version, OS, and addresses for Settings → Server Info.
     * Public system info fills the row; a signed-in Jellyfin server (not Silo) also supplies the OS display name.
     */
    suspend fun loadServerInfo(): ServerInfoSnapshot {
        val state = _state.value
        val session = state.session
        val active = state.localServerUrl ?: session?.serverUrl
        fun String?.filled(): String? = this?.trim()?.ifEmpty { null }
        fun productLabel(productName: String?): String =
            productName.filled() ?: session?.serverTypeName ?: "Jellyfin"
        var name = session?.serverName.filled()
        var version = session?.serverVersion.filled()
        var product = productLabel(null)
        var operatingSystem: String? = null
        var localAddress: String? = null
        if (session == null || active.isNullOrBlank()) {
            return ServerInfoSnapshot(name, product, version, operatingSystem, active, localAddress)
        }
        if (session.isEmbyServer) {
            EmbyApi.publicInfo(active)?.let { info ->
                name = info.serverName.filled() ?: name
                version = info.version.filled() ?: version
                product = productLabel(info.productName)
            }
        } else {
            val library = jellyfin ?: JellyfinLibrary(getApplication(), active)
            runCatching { library.publicSystemInfo() }.getOrNull()?.let { info ->
                name = info.serverName.filled() ?: name
                version = info.version.filled() ?: version
                product = productLabel(info.productName)
                operatingSystem = info.operatingSystem.filled()
                localAddress = info.localAddress.filled()
            }
            if (jellyfin != null && !session.isSiloServer) {
                runCatching { jellyfin?.systemInfo() }.getOrNull()?.let { info ->
                    name = info.serverName.filled() ?: name
                    version = info.version.filled() ?: version
                    product = productLabel(info.productName)
                    operatingSystem = info.operatingSystemDisplayName.filled()
                        ?: info.operatingSystem.filled()
                        ?: operatingSystem
                    localAddress = info.localAddress.filled() ?: localAddress
                }
            }
        }
        return ServerInfoSnapshot(name, product, version, operatingSystem, active, localAddress)
    }

    fun saveHomeNetwork(profile: HomeNetworkProfile) {
        val session = _state.value.session ?: return
        homeNetworks.save(session.accountId, profile)
        refreshRoute()
    }

    /** Picks the local address on home Wi-Fi when it answers, and the saved address otherwise. */
    private suspend fun refreshRouteNow() {
        val session = _state.value.session
        if (session == null) {
            ServerRoute.set(null, null)
            _state.update { it.copy(localServerUrl = null) }
            return
        }
        val local = HomeNetwork.resolve(getApplication(), homeNetworks.load(session.accountId))
        if (_state.value.session?.accountId != session.accountId) return
        ServerRoute.set(session.serverUrl, local)
        _state.update { it.copy(localServerUrl = local) }
    }

    fun refreshRoute() {
        routeJob?.cancel()
        val session = _state.value.session
        if (session == null) {
            ServerRoute.set(null, null)
            _state.update { it.copy(localServerUrl = null) }
            return
        }
        routeJob = viewModelScope.launch {
            kotlinx.coroutines.delay(300)
            val local = HomeNetwork.resolve(getApplication(), homeNetworks.load(session.accountId))
            if (_state.value.session?.accountId != session.accountId) return@launch
            ServerRoute.set(session.serverUrl, local)
            _state.update { it.copy(localServerUrl = local) }
        }
    }

    override fun onCleared() {
        sessionSocket.disconnect()
        embySocket.disconnect()
        runCatching {
            getApplication<Application>().getSystemService(ConnectivityManager::class.java)?.unregisterNetworkCallback(networkCallback)
        }
        super.onCleared()
    }

    /** Silo's socket only keeps alive: it has no SyncPlay and no remote control. Emby has its own socket. */
    private fun bindSessionSocket(session: SavedSession) {
        if (session.isEmbyServer) {
            sessionSocket.disconnect()
            emby?.let { embySocket.connect(it, ::handleEmbySocket) }
            return
        }
        embySocket.disconnect()
        if (session.isSiloServer) {
            sessionSocket.disconnect()
            return
        }
        val library = jellyfin ?: return
        sessionSocket.connect(session, library, object : SessionSocket.Events {
            override fun onGroupJoined(groupId: String, name: String) {
                _state.update {
                    it.copy(syncPlayGroupId = groupId, syncPlayGroupName = name.ifBlank { it.syncPlayGroupName })
                }
            }

            override fun onGroupLeft() {
                _state.update { it.copy(syncPlayGroupId = null, syncPlayGroupName = null, syncPlayPlaylistItemId = null) }
            }

            override fun onPlayQueue(itemId: String, playlistItemId: String, startSeconds: Double) {
                presentSyncPlayItem(itemId, playlistItemId, startSeconds)
            }

            override fun onSyncPlayCommand(command: SendCommandType, positionSeconds: Double?) {
                applySyncPlayCommand(command, positionSeconds)
            }

            override fun onRemotePlay(itemId: String) {
                if (_state.value.syncPlayGroupId != null) presentSyncPlayItem(itemId, _state.value.syncPlayPlaylistItemId, 0.0)
            }

            override fun onRemoteStop() {
                if (_state.value.syncPlayGroupId == null) applyRemoteStop()
            }

            override fun onPlaystate(command: PlaystateCommand, positionSeconds: Double?) {
                if (_state.value.syncPlayGroupId != null) return
                when (command) {
                    PlaystateCommand.PAUSE -> _playerDirectives.tryEmit(PlayerDirective.Pause)
                    PlaystateCommand.UNPAUSE -> _playerDirectives.tryEmit(PlayerDirective.Play)
                    PlaystateCommand.SEEK -> positionSeconds?.let { _playerDirectives.tryEmit(PlayerDirective.Seek(it)) }
                    PlaystateCommand.STOP -> applyRemoteStop()
                    else -> Unit
                }
            }
        })
    }

    /** Emby has no SyncPlay, so Play opens the title here and transport commands steer the open player. */
    private fun handleEmbySocket(event: EmbySocketEvent) {
        when (event) {
            is EmbySocketEvent.Play -> {
                val id = event.itemId ?: return
                if (!event.command.equals("PlayNow", ignoreCase = true)) return
                viewModelScope.launch {
                    val item = runCatching { embyClient()?.mediaItem(id) }.getOrNull() ?: return@launch
                    play(item.copy(playbackPosition = event.startSeconds.coerceAtLeast(0.0)))
                }
            }
            is EmbySocketEvent.Playstate -> when (event.command.lowercase()) {
                "pause" -> _playerDirectives.tryEmit(PlayerDirective.Pause)
                "unpause" -> _playerDirectives.tryEmit(PlayerDirective.Play)
                "playpause" -> _playerDirectives.tryEmit(if (playerPaused) PlayerDirective.Play else PlayerDirective.Pause)
                "seek" -> event.seekSeconds?.let { _playerDirectives.tryEmit(PlayerDirective.Seek(it)) }
                "stop" -> applyRemoteStop()
            }
            is EmbySocketEvent.Message -> SessionMessageCenter.present(
                getApplication(),
                SessionDisplayMessage(System.nanoTime().toString(), event.header, event.text, event.timeoutMs),
            )
            else -> Unit
        }
    }

    private fun presentSyncPlayItem(itemId: String, playlistItemId: String?, startSeconds: Double) {
        if (playlistItemId != null) {
            _state.update { it.copy(syncPlayPlaylistItemId = playlistItemId) }
        }
        val playing = _state.value.screen as? Screen.Player
        if (playing != null && playing.plan.item.id == itemId) {
            notifySyncPlayReady(playing.plan.startTimeSeconds)
            return
        }
        viewModelScope.launch {
            val loaded = runCatching { jellyfinClient().mediaItem(userUuid(), itemId) }.getOrNull()
                ?: runCatching { jellyfinClient().detail(userUuid(), itemId).item }.getOrNull()
            if (loaded == null) {
                _state.update { it.copy(message = "SyncPlay couldn’t open that title.") }
                return@launch
            }
            play(loaded.copy(playbackPosition = startSeconds.coerceAtLeast(0.0)), fromSyncPlay = true)
        }
    }

    private fun applySyncPlayCommand(command: SendCommandType, positionSeconds: Double?) {
        when (command) {
            SendCommandType.PAUSE -> _playerDirectives.tryEmit(PlayerDirective.Pause)
            SendCommandType.UNPAUSE -> _playerDirectives.tryEmit(PlayerDirective.Play)
            SendCommandType.SEEK -> positionSeconds?.let { seconds ->
                _playerDirectives.tryEmit(PlayerDirective.Seek(seconds))
                notifySyncPlayReady(seconds)
            }
            SendCommandType.STOP -> applyRemoteStop()
        }
    }

    private fun notifySyncPlayReady(positionSeconds: Double, isPlaying: Boolean = true) {
        if (_state.value.syncPlayGroupId == null || _state.value.isEveyServer) return
        viewModelScope.launch {
            var playlistId = _state.value.syncPlayPlaylistItemId
            if (playlistId == null) {
                repeat(15) {
                    kotlinx.coroutines.delay(100)
                    playlistId = _state.value.syncPlayPlaylistItemId
                    if (playlistId != null) return@repeat
                }
            }
            if (_state.value.syncPlayGroupId == null) return@launch
            runCatching { jellyfinClient().syncPlayReady(isPlaying, playlistId, positionSeconds) }
        }
    }

    private fun applyRemoteStop() {
        if (_state.value.screen is Screen.Player) back()
    }

    private fun playbackTarget(item: MediaItem): MediaItem {
        val detail = _state.value.detail
        return if (detail != null && detail.item.id == item.id) {
            MediaItem.heroPlaybackItem(item, detail.episodes)
        } else {
            item
        }
    }

    private suspend fun resolvePlaybackTarget(item: MediaItem): MediaItem {
        val fromDetail = playbackTarget(item)
        if (fromDetail.kind != MediaKind.Series && fromDetail.kind != MediaKind.Season) return fromDetail
        val seriesId = if (fromDetail.kind == MediaKind.Season) fromDetail.seriesId ?: fromDetail.id else fromDetail.id
        val home = _state.value.home
        MediaItem.preferredEpisode(
            (home.continueWatching + home.nextUp).filter { it.kind == MediaKind.Episode && it.seriesId == seriesId },
        )?.let { return it }
        val session = _state.value.session ?: return fromDetail
        return pick({ it.playableItem(fromDetail) }, { it.playableItem(UUID.fromString(session.userId), fromDetail) }, { it.playableItem(fromDetail) })
    }

    private suspend fun signInEmby(url: String, username: String, password: String) {
        val library = EmbyLibrary(getApplication(), url)
        val session = embySession(url, library, library.login(username.trim(), password), username.trim())
        jellyfin = null
        emby = library
        vault.save(session)
        _state.update { it.copy(session = session, accounts = vault.accounts(), busy = false, screen = Screen.Library) }
        refreshRoute()
        refreshLibrary()
    }

    /** Emby admins are treated as regular users until server tools come to Emby. Its user has no server name. */
    private suspend fun embySession(url: String, library: EmbyLibrary, result: EmbyAuthResult, typedName: String): SavedSession =
        SavedSession(
            serverUrl = url,
            accessToken = library.api.accessToken.orEmpty(),
            userId = library.userId,
            userName = result.user?.name?.takeIf { it.isNotBlank() } ?: typedName,
            deviceId = library.api.deviceId,
            userImageTag = result.user?.primaryImageTag,
            serverName = EmbyApi.publicInfo(url)?.serverName?.trim()?.ifEmpty { null },
            serverKind = ServerKind.Emby,
        )

    private suspend fun signInJellyfin(url: String, username: String, password: String) {
        val library = JellyfinLibrary(getApplication(), url)
        val result = library.login(username.trim(), password)
        jellyfin = library
        val user = result.user ?: throw ZelefinException.missingUser()
        storeJellyfin(
            url = url,
            token = result.accessToken.orEmpty(),
            userId = user.id.toString(),
            userName = user.name ?: username,
            imageTag = user.primaryImageTag,
            serverName = null,
            serverVersion = null,
            isSiloServer = library.detectSiloServer() == true,
        )
        _state.update { it.copy(busy = false, screen = Screen.Library) }
        refreshLibrary()
        _state.value.session?.let(::bindSessionSocket)
    }

    private fun storeJellyfin(
        url: String,
        token: String,
        userId: String,
        userName: String,
        imageTag: String?,
        serverName: String?,
        serverVersion: String?,
        isSiloServer: Boolean,
    ) {
        val session = SavedSession(
            serverUrl = url,
            accessToken = token,
            userId = userId,
            userName = SavedSession.displayName(userName, isSiloServer),
            deviceId = vault.deviceId,
            userImageTag = imageTag,
            serverName = serverName,
            serverVersion = serverVersion,
            isSiloServer = isSiloServer,
        )
        vault.save(session)
        _state.update { it.copy(session = session, accounts = vault.accounts()) }
        refreshRoute()
    }

    private fun restore(saved: SavedSession) {
        if (saved.isEveyServer) {
            jellyfin = null
            emby = null
            val library = makeEvey(saved)
            evey = library
            eveyAlertJob?.cancel()
            eveyAlertJob = viewModelScope.launch {
                launch {
                    app.zelefin.client.evey.EveyPush.sync(getApplication(), library, saved.accountId)
                    // A new Firebase token is a new address.
                    ZelefinPush.tokens.collect { app.zelefin.client.evey.EveyPush.sync(getApplication(), library, saved.accountId) }
                }
                app.zelefin.client.evey.EveyAlertMonitor(getApplication(), library, saved.accountId).run()
            }
            return
        }
        eveyAlertJob?.cancel()
        evey = null
        if (saved.isEmbyServer) {
            jellyfin = null
            val library = EmbyLibrary(getApplication(), saved.serverUrl, saved.accessToken, saved.userId)
            emby = library
            viewModelScope.launch { refreshEmbyAccount(saved, library) }
            return
        }
        emby = null
        val library = JellyfinLibrary(getApplication(), saved.serverUrl, saved.accessToken)
        jellyfin = library
        viewModelScope.launch { refreshSiloDetection(saved, library) }
    }

    /** Keeps the saved name and picture in step with the Emby user. */
    private suspend fun refreshEmbyAccount(saved: SavedSession, library: EmbyLibrary) {
        val (name, tag) = runCatching { library.currentAccount() }.getOrNull() ?: return
        val latest = _state.value.session?.takeIf { it.accountId == saved.accountId } ?: return
        val updated = latest.copy(userName = name ?: latest.userName, userImageTag = tag)
        if (updated == latest) return
        vault.save(updated)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
    }

    /** Keeps [SavedSession.isSiloServer] current, e.g. for accounts signed in before Silo was detected. */
    private suspend fun refreshSiloDetection(saved: SavedSession, library: JellyfinLibrary) {
        val silo = library.detectSiloServer() ?: return
        val latest = _state.value.session?.takeIf { it.accountId == saved.accountId } ?: return
        if (latest.isSiloServer == silo) return
        val updated = latest.copy(isSiloServer = silo)
        vault.save(updated)
        _state.update { it.copy(session = updated, accounts = vault.accounts()) }
        plugins.refresh()
        bindSessionSocket(updated)
    }

    private suspend fun currentHome(): HomeFeed {
        val hero = JellyfinLibrary.HeroContent.entries.first { it.name == app.zelefin.client.ui.HomeLayoutPreferences.heroContent.name }
        val base = visibleHome(
            pick({ it.home(hero) }, { it.home(UUID.fromString(_state.value.session?.userId), hero) }, { it.home(hero) }),
        )
        return withCustomHomeRows(base)
    }

    /** Loads up to 24 items per enabled custom Home row; empty shelves are omitted. */
    private suspend fun withCustomHomeRows(feed: HomeFeed): HomeFeed {
        val rows = CustomHomeRows.rows.filter { it.enabled }
        if (rows.isEmpty()) return feed.copy(customRows = emptyList())
        val sections = rows.mapNotNull { row ->
            val items = runCatching { browseCustomHomeRow(row).take(24) }.getOrDefault(emptyList())
            if (items.isEmpty()) null
            else HomeSection(
                id = "custom-${row.id}",
                title = row.title,
                style = HomeRowStyle.Portrait,
                items = items,
            )
        }
        return feed.copy(customRows = sections)
    }

    private suspend fun browseCustomHomeRow(row: CustomHomeRow): List<MediaItem> {
        val query = row.browseQuery.forServer()
        val scope = customHomeScope(row.resolvedScope)
        return pick(
            { it.browse(scope, query) },
            { it.browse(userUuid(), scope, query) },
            { it.browse(scope, query) },
        )
    }

    private fun customHomeScope(scope: CustomHomeRowScope): JellyfinScope {
        val kinds = when (scope) {
            CustomHomeRowScope.Movies -> listOf(org.jellyfin.sdk.model.api.BaseItemKind.MOVIE)
            CustomHomeRowScope.Shows -> listOf(org.jellyfin.sdk.model.api.BaseItemKind.SERIES)
            CustomHomeRowScope.Both -> listOf(
                org.jellyfin.sdk.model.api.BaseItemKind.MOVIE,
                org.jellyfin.sdk.model.api.BaseItemKind.SERIES,
            )
        }
        return JellyfinScope(kinds)
    }

    /** Pulls Interface and Library layout choices from Jellyfin display preferences (iOS `pullDisplayPreferences`). */
    fun pullDisplayPreferences() {
        val session = _state.value.session ?: return
        val revision = displayPreferencesRevision
        viewModelScope.launch {
            val prefs = runCatching {
                pick({ it.displayPreferenceCustomPrefs() }, { it.displayPreferenceCustomPrefs(userUuid()) })
            }.getOrNull() ?: return@launch
            if (_state.value.session?.accountId != session.accountId) return@launch
            // Changed here while this was in flight: the server's copy is older, so it mustn't win.
            if (displayPreferencesRevision != revision) return@launch
            val context = getApplication<Application>()
            val layout = app.zelefin.client.ui.HomeLayoutPreferences
            val before = layout.mergeContinueAndNextUp to layout.heroContent
            app.zelefin.client.ui.TabPreferences.applySyncedOrder(context, prefs[SyncTabOrder])
            // Custom rows first so slot order can resolve `custom:<id>` tokens.
            CustomHomeRows.applySynced(context, prefs[SyncCustomHomeRows])
            layout.applySynced(
                context,
                orderRaw = prefs[SyncHomeRowOrder],
                hiddenRaw = prefs[SyncHomeRowHidden],
                merge = prefs[SyncMerge]?.let { it == "true" || it == "1" },
                hero = prefs[SyncHero],
            )
            val libraryOrder = prefs[SyncLibraryOrder]
            val libraryHidden = prefs[SyncLibraryHidden]
            val pageHidden = prefs[SyncLibraryPageHidden]
            if (libraryOrder != null || libraryHidden != null || pageHidden != null) {
                val current = _state.value.libraryLayout
                val parsedHidden = libraryHidden?.let(LibraryLayout::parseHidden)
                val next = current.copy(
                    order = libraryOrder?.let { LibraryLayout.parseOrder(it).first } ?: current.order,
                    statsAbove = libraryOrder?.let { LibraryLayout.parseOrder(it).second } ?: current.statsAbove,
                    hidden = parsedHidden?.first ?: current.hidden,
                    hiddenBlocks = pageHidden?.let(::libraryBlocks) ?: current.hiddenBlocks,
                    usesDefaultHidden = parsedHidden?.second ?: current.usesDefaultHidden,
                )
                if (next != current) {
                    layoutStore.save(next)
                    _state.update { it.copy(libraryLayout = next) }
                }
            }
            if (before != (layout.mergeContinueAndNextUp to layout.heroContent)) refreshLibrary()
        }
    }

    /** Pushes Interface and Library layout choices to Jellyfin display preferences (iOS `pushDisplayPreferences`). */
    /** Bumped on every local change, so a pull already in flight knows it's stale. */
    private var displayPreferencesRevision = 0

    fun pushDisplayPreferences() {
        if (_state.value.session == null) return
        displayPreferencesRevision += 1
        val layout = app.zelefin.client.ui.HomeLayoutPreferences
        val libraryLayout = _state.value.libraryLayout
        val prefs = mapOf(
            SyncTabOrder to app.zelefin.client.ui.DockTab.rawOrder(app.zelefin.client.ui.TabPreferences.order),
            SyncMerge to if (layout.mergeContinueAndNextUp) "true" else "false",
            SyncHomeRowOrder to HomeRowSlot.rawOrder(layout.slots),
            SyncHomeRowHidden to app.zelefin.client.ui.HomeRowKind.rawHidden(layout.hidden),
            SyncHero to layout.heroContent.raw,
            SyncCustomHomeRows to CustomHomeRows.encode(),
            SyncLibraryOrder to libraryLayout.encodedOrder(),
            SyncLibraryHidden to libraryLayout.encodedHidden(),
            SyncLibraryPageHidden to if (libraryLayout.hiddenBlocks.isEmpty()) {
                "none"
            } else {
                libraryLayout.hiddenBlocks.map { it.name.lowercase() }.sorted().joinToString(",")
            },
        )
        viewModelScope.launch {
            runCatching { pick({ it.updateDisplayPreferenceCustomPrefs(prefs) }, { it.updateDisplayPreferenceCustomPrefs(userUuid(), prefs) }) }
        }
    }

    private fun libraryBlocks(raw: String): Set<LibraryPageBlock> = when (raw.trim()) {
        "" -> emptySet()
        "none" -> emptySet()
        else -> raw.split(',').mapNotNull { token -> LibraryPageBlock.entries.firstOrNull { it.name.lowercase() == token.trim() } }.toSet()
    }

    /** Opens a custom library pinned to the dock. */
    fun selectDockRoom(room: LibraryRoom) {
        _state.update { it.copy(tab = AppTab.Room, dockRoomId = room.id, screen = Screen.Library) }
        ensureBrowseGrid(LibraryRoute.Room(room))
    }

    private fun visibleHome(feed: HomeFeed): HomeFeed {
        val session = _state.value.session ?: return feed
        val app = getApplication<Application>()
        return feed.copy(
            continueWatching = HomeQueueHideStore.filter(app, feed.continueWatching, session.userId, JellyfinEnhancedHomeSurface.ContinueWatching),
            nextUp = HomeQueueHideStore.filter(app, feed.nextUp, session.userId, JellyfinEnhancedHomeSurface.NextUp),
        )
    }

    /** Jellyfin Enhanced hide; the title leaves the row right away and comes back if the server says no. Returns an error message. */
    suspend fun hideFromHome(item: MediaItem, surface: JellyfinEnhancedHomeSurface): String? {
        val session = _state.value.session ?: return null
        if (surface == JellyfinEnhancedHomeSurface.ContinueWatching && !plugins.state.value.jellyfin.enhancedRemoveContinueWatching) {
            return "Remove from Continue Watching is turned off in Jellyfin Enhanced."
        }
        val app = getApplication<Application>()
        HomeQueueHideStore.insert(app, item.id, session.userId, surface)
        _state.update { it.copy(home = visibleHome(it.home)) }
        return try {
            plugins.hideFromHome(item.id, surface)
            _state.value.session?.let { snapshots.saveHome(it, _state.value.home, _state.value.libraries) }
            null
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (error: Throwable) {
            HomeQueueHideStore.remove(app, item.id, session.userId)
            refreshLibrary()
            error.message ?: "Jellyfin Enhanced couldn’t remove this title."
        }
    }

    fun openLibraryRoute(route: LibraryRoute) {
        _state.update { state ->
            if (state.tab == AppTab.Search) {
                val path = state.searchPath + route
                state.copy(searchPath = path, libraryGrids = state.libraryGrids.filterKeys { it in path || it in state.libraryPath }, message = null)
            } else {
                val path = state.libraryPath + route
                state.copy(libraryPath = path, libraryGrids = state.libraryGrids.filterKeys { it in path || it in state.searchPath }, message = null)
            }
        }
        when (route) {
            LibraryRoute.Genres -> loadGenres()
            LibraryRoute.Downloaded, LibraryRoute.Stats -> Unit
            is LibraryRoute.Discover -> plugins.loadDiscoverGrid(route.query)
            is LibraryRoute.DiscoverTitle -> Unit
            else -> loadLibraryGrid(route)
        }
    }

    fun applyLibraryQuery(route: LibraryRoute, query: CatalogBrowseQuery) {
        if (_state.value.libraryGrids[route]?.query == query) return
        queryStore.save(CatalogQueryStore.routeKey(route), query, _state.value.session?.userId)
        updateGrid(route) { copy(query = query) }
        loadLibraryGrid(route)
    }

    fun refreshLibraryGrid(route: LibraryRoute) = loadLibraryGrid(route, refreshing = true)

    fun refreshLibraryOverview() = loadLibraryOverview(force = true)

    fun loadLibraryFilters(route: LibraryRoute) {
        viewModelScope.launch {
            val items = _state.value.libraryGrids[route]?.items.orEmpty()
            val options = runCatching {
                pick({ it.catalogFilters(jellyfinScope(route)) }, { it.catalogFilters(userUuid(), jellyfinScope(route)) }, { it.catalogFilters(jellyfinScope(route)) })
            }.getOrDefault(catalogOptionsFromItems(items))
            updateGrid(route) { copy(filters = options.forServer()) }
        }
    }

    fun updateLibraryLayout(layout: LibraryLayout) {
        layoutStore.save(layout)
        _state.update { it.copy(libraryLayout = layout) }
        loadRoomDetails()
        pushDisplayPreferences()
    }

    fun resetLibraryLayout() {
        layoutStore.reset()
        _state.update { it.copy(libraryLayout = LibraryLayout()) }
        loadRoomDetails()
        pushDisplayPreferences()
    }

    private fun updateGrid(route: LibraryRoute, transform: LibraryGridState.() -> LibraryGridState) {
        _state.update { state ->
            val current = state.libraryGrids[route] ?: LibraryGridState()
            state.copy(libraryGrids = state.libraryGrids + (route to current.transform()))
        }
    }

    private fun userUuid(): UUID = UUID.fromString(_state.value.session?.userId)

    /** One title by id from whichever server is signed in; null when it can't be read. */
    suspend fun lookupItem(id: String): MediaItem? = runCatching {
        if (_state.value.isEveyServer) evey?.mediaItem(id)
        else if (_state.value.isEmbyServer) embyClient()?.mediaItem(id) else jellyfinClient().mediaItem(userUuid(), id)
    }.getOrElse { if (it is CancellationException) throw it else null }

    private fun CatalogBrowseQuery.forServer(): CatalogBrowseQuery = when {
        _state.value.isSiloServer -> forSiloServer()
        _state.value.isEmbyServer -> forEmbyServer()
        else -> this
    }

    private fun CatalogFilterOptions.forServer(): CatalogFilterOptions = when {
        _state.value.isSiloServer -> forSiloServer()
        _state.value.isEmbyServer -> forEmbyServer()
        else -> this
    }

    /** Silo leaves out Live TV rooms; Emby lists one only when Live TV is set up. */
    private val ZelefinUiState.hidesLiveTv: Boolean get() = isSiloServer

    private fun jellyfinScope(route: LibraryRoute): JellyfinScope {
        val titles = listOf(org.jellyfin.sdk.model.api.BaseItemKind.MOVIE, org.jellyfin.sdk.model.api.BaseItemKind.SERIES)
        return when (route) {
            is LibraryRoute.Room -> JellyfinLibrary.scope(route.room)
            is LibraryRoute.Genre -> JellyfinScope(titles, genreIds = listOf(route.genre.id))
            is LibraryRoute.Collection -> JellyfinScope(emptyList(), parentId = route.id)
            is LibraryRoute.Person -> JellyfinScope(titles, personIds = listOf(route.id))
            is LibraryRoute.Studio -> JellyfinScope(titles, studioIds = listOf(route.id))
            LibraryRoute.AllCollections -> JellyfinScope(listOf(org.jellyfin.sdk.model.api.BaseItemKind.BOX_SET))
            is LibraryRoute.CustomHome -> {
                val row = CustomHomeRows.row(route.id)
                customHomeScope(row?.resolvedScope ?: CustomHomeRowScope.Movies)
            }
            else -> JellyfinScope(titles)
        }
    }

    private fun loadLibraryGrid(route: LibraryRoute, refreshing: Boolean = false) {
        val stored = when {
            _state.value.libraryGrids[route]?.query != null -> _state.value.libraryGrids[route]!!.query
            route is LibraryRoute.CustomHome -> {
                CustomHomeRows.row(route.id)?.browseQuery
                    ?: queryStore.load(CatalogQueryStore.routeKey(route), _state.value.session?.userId)
            }
            else -> queryStore.load(CatalogQueryStore.routeKey(route), _state.value.session?.userId)
        }
        if (_state.value.libraryGrids[route]?.query != stored) {
            updateGrid(route) { copy(query = stored) }
        }
        val query = stored.forServer()
        val effective = if (route == LibraryRoute.Favorites) {
            query.copy(statuses = query.statuses + CatalogStatusFilter.Favorite)
        } else {
            query
        }
        updateGrid(route) { copy(loading = items.isEmpty() && !refreshing, refreshing = refreshing) }
        gridJobs.remove(route)?.cancel()
        gridJobs[route] = viewModelScope.launch {
            val gridJob = this
            runCatching {
                val onPage: (List<MediaItem>) -> Unit = { page ->
                    if (gridJob.isActive) updateGrid(route) { copy(items = page, loading = false) }
                }
                when (route) {
                    LibraryRoute.Watchlist -> if (_state.value.isSiloServer) emptyList() else pick({ it.watchlistItems() }, { it.watchlistItems(userUuid()) }, { it.watchlistItems() })
                    else -> pick(
                        { it.browse(jellyfinScope(route), effective, onPage) },
                        { it.browse(userUuid(), jellyfinScope(route), effective, onPage) },
                        { it.browse(jellyfinScope(route), effective, onPage) },
                    )
                }
            }.onSuccess { items ->
                updateGrid(route) { copy(items = items, loading = false, refreshing = false) }
            }.onFailure { error ->
                if (error is CancellationException) throw error
                updateGrid(route) { copy(loading = false, refreshing = false) }
            }
        }
    }

    private fun loadGenres() {
        if (_state.value.libraryOverview.genres.isNotEmpty()) return
        _state.update { it.copy(libraryOverview = it.libraryOverview.copy(genresLoading = true)) }
        viewModelScope.launch {
            val genres = runCatching { pick({ it.genres() }, { it.genres(userUuid()) }, { it.genres() }) }.getOrDefault(emptyList())
            _state.update { it.copy(libraryOverview = it.libraryOverview.copy(genres = withGenrePosters(genres), genresLoading = false)) }
        }
    }

    private suspend fun withGenrePosters(genres: List<LibraryGenre>): List<LibraryGenre> {
        if (genres.isEmpty()) return genres
        val covers = runCatching {
            pick({ it.genreCoverItems() }, { it.genreCoverItems(userUuid()) }, { it.genreCoverItems() })
        }.getOrDefault(emptyList())
        val session = _state.value.session
        val posterUrl: (MediaItem) -> String? = { cover ->
            cover.posterUrl ?: session?.let { ArtworkUrls.primary(it.serverUrl, cover, it.accessToken) }
        }
        val assigned = assignGenrePosters(genres, covers, posterUrl)
        return fillMissingGenrePosters(assigned, posterUrl) { genre ->
            runCatching {
                pick(
                    { it.genreCoverItems(genre.id) },
                    { it.genreCoverItems(userUuid(), genre.id) },
                    { it.genreCoverItems(genre.id) },
                )
            }.getOrDefault(emptyList())
        }
    }

    private suspend fun jellyfinServerCounts(rooms: List<LibraryRoom>): LibraryCounts {
        embyClient()?.let { return it.serverCounts() }
        if (_state.value.isEveyServer) return evey?.serverCounts() ?: throw ZelefinException.missingUser()
        val client = jellyfinClient()
        val counts = client.serverCounts(userUuid())
        if (rooms.none { it.kind == LibraryKind.YouTube }) return counts
        return counts.separatingYouTube(client.youTubeCounts(userUuid(), rooms))
    }

    private fun loadLibraryOverview(force: Boolean = false) {
        val account = _state.value.session?.accountId
        if (!force && account != null && account == overviewLoadedFor && _state.value.libraries.isNotEmpty()) {
            refreshLibraryStats()
            return
        }
        overviewJob?.cancel()
        overviewJob = viewModelScope.launch {
            val job = coroutineContext[Job]
            if (force) _state.update { it.copy(libraryRefreshing = true) }
            try {
                _state.update { it.copy(librariesLoading = it.libraries.isEmpty()) }
                if (_state.value.libraries.isNotEmpty()) loadRoomDetails()
                val roomsReady = CompletableDeferred<List<LibraryRoom>>()
                val countsJob = launch {
                    val counts = runCatching { jellyfinServerCounts(roomsReady.await()) }.getOrNull()
                    if (counts != null) _state.update { it.copy(libraryOverview = it.libraryOverview.copy(counts = counts)) }
                }
                launch {
                    val collections = runCatching { pick({ it.collectionPreview() }, { it.collectionPreview(userUuid()) }) }
                        .onFailure { if (it is CancellationException) throw it }
                        .getOrDefault(emptyList())
                    _state.update { it.copy(libraryOverview = it.libraryOverview.copy(collections = collections)) }
                }
                runCatching { pick({ it.libraries() }, { it.libraries(userUuid()) }, { it.libraries() }) }.onSuccess { rooms ->
                    roomsReady.complete(rooms)
                    val changed = rooms != _state.value.libraries
                    overviewLoadedFor = account
                    _state.update { it.copy(libraries = rooms, librariesLoading = false, message = null) }
                    _state.value.session?.let { snapshots.saveHome(it, _state.value.home, rooms) }
                    if (changed || _state.value.libraryOverview.covers.isEmpty()) loadRoomDetails()
                }.onFailure { error ->
                    if (error is CancellationException) throw error
                    roomsReady.complete(_state.value.libraries)
                    _state.update { it.copy(librariesLoading = false, message = if (it.libraries.isEmpty()) error.message else it.message) }
                }
                countsJob.join()
            } finally {
                if (force && overviewJob == job) _state.update { it.copy(libraryRefreshing = false) }
            }
        }
    }

    private fun loadRoomDetails(onlyMissing: Boolean = false) {
        val state = _state.value
        val rooms = state.libraryLayout.displayed(state.libraries.libraryTabRooms(state.hidesLiveTv))
        viewModelScope.launch {
            rooms.forEach { room ->
                if (!onlyMissing || room.id !in state.libraryOverview.roomCounts) launch {
                    val counts = runCatching { pick({ it.roomCounts(room) }, { it.roomCounts(userUuid(), room) }, { it.roomCounts(room) }) }.getOrNull() ?: return@launch
                    _state.update {
                        it.copy(libraryOverview = it.libraryOverview.copy(roomCounts = it.libraryOverview.roomCounts + (room.id to counts)))
                    }
                }
                if (room.kind == LibraryKind.LiveTV || state.libraryOverview.covers[room.id]?.isNotEmpty() == true) return@forEach
                launch {
                    val covers = runCatching { pick({ it.previewItems(room) }, { it.previewItems(userUuid(), room) }, { it.previewItems(room) }) }.getOrDefault(emptyList())
                    if (covers.isEmpty()) return@launch
                    _state.update {
                        it.copy(libraryOverview = it.libraryOverview.copy(covers = it.libraryOverview.covers + (room.id to covers)))
                    }
                }
            }
        }
    }

    fun applyCatalogQuery(tab: AppTab, query: CatalogBrowseQuery) {
        val current = if (tab == AppTab.Movies) _state.value.movieQuery else _state.value.showQuery
        if (current == query) return
        _state.update { if (tab == AppTab.Movies) it.copy(movieQuery = query) else it.copy(showQuery = query) }
        loadCatalog(tab)
    }

    fun refreshCatalog(tab: AppTab) {
        loadCatalog(tab, refreshing = true)
    }

    fun loadCatalogFilters(tab: AppTab) {
        viewModelScope.launch {
            val items = if (tab == AppTab.Movies) _state.value.movies else _state.value.shows
            val kind = if (tab == AppTab.Movies) {
                org.jellyfin.sdk.model.api.BaseItemKind.MOVIE
            } else {
                org.jellyfin.sdk.model.api.BaseItemKind.SERIES
            }
            val options = runCatching {
                pick({ it.catalogFilters(JellyfinScope(listOf(kind))) }, { it.catalogFilters(userUuid(), kind) }, { it.catalogFilters(JellyfinScope(listOf(kind))) })
            }.getOrDefault(catalogOptionsFromItems(items))
                .forServer()
            _state.update { if (tab == AppTab.Movies) it.copy(movieFilters = options) else it.copy(showFilters = options) }
        }
    }

    private fun loadCatalog(tab: AppTab, refreshing: Boolean = false) {
        val session = _state.value.session
        val kind = if (tab == AppTab.Movies) "movies" else "shows"
        val query = (if (tab == AppTab.Movies) _state.value.movieQuery else _state.value.showQuery).forServer()
        val empty = if (tab == AppTab.Movies) _state.value.movies.isEmpty() else _state.value.shows.isEmpty()
        _state.update {
            if (tab == AppTab.Movies) {
                it.copy(moviesRefreshing = refreshing, moviesLoading = empty && !refreshing)
            } else {
                it.copy(showsRefreshing = refreshing, showsLoading = empty && !refreshing)
            }
        }
        val previous = if (tab == AppTab.Movies) movieCatalogJob else showCatalogJob
        previous?.cancel()
        val job = viewModelScope.launch {
            val catalogJob = this
            if (query.isDefault && empty && session != null) {
                val cached = withContext(Dispatchers.IO) { snapshots.loadCatalog(session, kind) }
                if (cached != null) {
                    _state.update {
                        if (tab == AppTab.Movies) it.copy(movies = cached, moviesLoading = false)
                        else it.copy(shows = cached, showsLoading = false)
                    }
                }
            }
            runCatching {
                val itemKind = if (tab == AppTab.Movies) {
                    org.jellyfin.sdk.model.api.BaseItemKind.MOVIE
                } else {
                    org.jellyfin.sdk.model.api.BaseItemKind.SERIES
                }
                val onPage: (List<MediaItem>) -> Unit = { page ->
                    if (catalogJob.isActive) {
                        _state.update { state ->
                            if (tab == AppTab.Movies) state.copy(movies = page, moviesLoading = false)
                            else state.copy(shows = page, showsLoading = false)
                        }
                    }
                }
                pick(
                    { it.catalog(itemKind.serialName, query, onPage) },
                    { it.catalog(UUID.fromString(_state.value.session?.userId), itemKind, query, onPage) },
                    { it.browse(JellyfinScope(listOf(itemKind)), query, onPage) },
                )
            }.onSuccess { items ->
                _state.update {
                    if (tab == AppTab.Movies) {
                        it.copy(movies = items, moviesRefreshing = false, moviesLoading = false)
                    } else {
                        it.copy(shows = items, showsRefreshing = false, showsLoading = false)
                    }
                }
                if (query.isDefault) {
                    _state.value.session?.let { snapshots.saveCatalog(it, kind, items) }
                }
            }.onFailure { error ->
                if (error is CancellationException) throw error
                _state.update {
                    if (tab == AppTab.Movies) it.copy(moviesRefreshing = false, moviesLoading = false)
                    else it.copy(showsRefreshing = false, showsLoading = false)
                }
            }
        }
        if (tab == AppTab.Movies) movieCatalogJob = job else showCatalogJob = job
    }

    private suspend fun loadDetail(id: String): TitleDetail =
        pick({ it.detail(id) }, { it.detail(UUID.fromString(_state.value.session?.userId), id) }, { it.detail(id) }).also { detail ->
            if (detail.item.kind == MediaKind.Series) UnstartedShows.record(detail.item.id, detail.episodes)
        }

    private suspend fun showEpisodes(seriesId: String): List<MediaItem> =
        pick({ it.showEpisodes(seriesId) }, { it.showEpisodes(userUuid(), seriesId) }, { it.showEpisodes(seriesId) })

    private var eveyHeartbeat: Job? = null
    private var eveyPosition = 0.0
    private var eveyPaused = false

    /**
     * Evey answers a progress report with any command waiting for this player, so it reports on a
     * timer, which keeps going while paused, and straight away when pause changes.
     */
    private suspend fun reportToEvey(library: EveyLibrary, plan: PlaybackPlan, position: Double, paused: Boolean, start: Boolean) {
        val changed = start || paused != eveyPaused
        eveyPosition = position
        eveyPaused = paused
        if (start) {
            eveyHeartbeat?.cancel()
            eveyHeartbeat = viewModelScope.launch {
                while (true) {
                    kotlinx.coroutines.delay(5_000)
                    library.heartbeat(plan, eveyPosition, eveyPaused)?.let(::obeyEvey)
                }
            }
        }
        if (changed) library.heartbeat(plan, position, paused)?.let(::obeyEvey)
    }

    /** The command names Evey's own web player understands. */
    private fun obeyEvey(command: String) {
        when (command) {
            "pause" -> _playerDirectives.tryEmit(PlayerDirective.Pause)
            "play" -> _playerDirectives.tryEmit(PlayerDirective.Play)
            "stop" -> applyRemoteStop()
            else -> if (command.startsWith("message:")) {
                SessionMessageCenter.present(
                    getApplication(),
                    SessionDisplayMessage(System.nanoTime().toString(), "Message", command.removePrefix("message:"), 8000),
                )
            }
        }
    }

    private suspend fun report(plan: PlaybackPlan, position: Double, paused: Boolean, start: Boolean) {
        val eveyPlayer = evey
        if (_state.value.isEveyServer && eveyPlayer != null) {
            reportToEvey(eveyPlayer, plan, position, paused, start)
            return
        }
        pick(
            { if (start) it.reportStart(plan, position) else it.reportProgress(plan, position, paused) },
            { if (start) it.reportStart(plan, position) else it.reportProgress(plan, position, paused) },
            { if (start) it.reportStart(plan, position) else it.reportProgress(plan, position, paused) },
        )
    }

    /** Jellyfin's SDK reads item ids as UUIDs, so it must never be handed an Emby session. */
    private fun jellyfinClient(): JellyfinLibrary {
        if (_state.value.isEmbyServer || _state.value.isEveyServer) throw ZelefinException.server(EmbyUnsupported)
        return jellyfin ?: throw ZelefinException.missingUser()
    }

    private fun embyClient(): EmbyLibrary? = emby.takeIf { _state.value.isEmbyServer }

    private suspend fun <T> pick(
        onEmby: suspend (EmbyLibrary) -> T,
        onJellyfin: suspend (JellyfinLibrary) -> T,
        onEvey: (suspend (EveyLibrary) -> T)? = null,
    ): T {
        if (_state.value.isEveyServer) {
            val library = evey ?: throw ZelefinException.missingUser()
            return (onEvey ?: throw ZelefinException.server(EmbyUnsupported))(library)
        }
        if (_state.value.isEmbyServer) return onEmby(emby ?: throw ZelefinException.missingUser())
        return onJellyfin(jellyfinClient())
    }

    private fun ZelefinUiState.withItem(id: String, transform: MediaItem.() -> MediaItem): ZelefinUiState {
        fun List<MediaItem>.mapId() = map { if (it.id == id) it.transform() else it }
        return copy(
            home = home.copy(
                featured = home.featured.mapId(),
                continueWatching = home.continueWatching.mapId(),
                nextUp = home.nextUp.mapId(),
                recentMovies = home.recentMovies.mapId(),
                recentShows = home.recentShows.mapId(),
            ),
            movies = movies.mapId(),
            shows = shows.mapId(),
            libraryGrids = libraryGrids.mapValues { (_, grid) -> grid.copy(items = grid.items.mapId()) },
            detail = detail?.copy(
                item = if (detail.item.id == id) detail.item.transform() else detail.item,
                episodes = detail.episodes.mapId(),
                related = detail.related.mapId(),
                channel = detail.channel?.let { if (it.id == id) it.transform() else it },
                channelVideos = detail.channelVideos.mapId(),
            ),
        )
    }

    /** The address's host for the log, or what was typed when it isn't an address yet. */
    private fun logHost(url: String): String = runCatching { java.net.URI(url.trim()).host }.getOrNull() ?: url.trim()

    private fun serverKind(saved: SavedSession): String = when {
        saved.isEmbyServer -> "Emby"
        saved.isSiloServer -> "Silo"
        else -> "Jellyfin"
    }

    /** `Playing "Dune" (Movie) by DirectPlay: mkv, hevc, from host, at 0s` */
    private fun playbackLogLine(plan: PlaybackPlan): String {
        val facts = listOfNotNull(plan.container, plan.videoCodec).filter { it.isNotBlank() }.joinToString(", ")
        val version = if (plan.item.versions.size > 1) ", version ${plan.mediaSourceId ?: "default"} of ${plan.item.versions.size}" else ""
        return "Playing \"${plan.item.name}\" (${plan.item.kind}) by ${plan.method}: $facts, from ${logHost(plan.streamUrl)}, at ${plan.startTimeSeconds.toInt()}s$version"
    }

    /** [explain] can put a failure in the user's words; otherwise its own message shows. */
    private fun launch(status: String, explain: (Throwable) -> String? = { null }, block: suspend () -> Unit) {
        _state.update { it.copy(busy = true, message = status) }
        viewModelScope.launch {
            runCatching { block() }
                .onFailure { error ->
                    if (error !is CancellationException) {
                        ZelefinLog.error("App", "${status.removeSuffix("…")} failed: ${error.message ?: error::class.java.simpleName}")
                    }
                    _state.update { it.copy(busy = false, message = explain(error) ?: error.message ?: "Something went wrong.") }
                }
        }
    }

    /**
     * The server no longer has [item], usually because it was removed or added again under a new ID.
     * Now Playing still pointing at it is dropped, so it isn't offered again.
     */
    private fun missingTitle(error: Throwable, item: MediaItem): String? {
        if ((error as? InvalidStatusException)?.status != 404) return null
        if (_state.value.nowPlaying?.id == item.id) clearNowPlaying()
        return "\"${item.name}\" isn't on the server anymore. It may have been removed, or added again. Find it in your library to play it."
    }
}

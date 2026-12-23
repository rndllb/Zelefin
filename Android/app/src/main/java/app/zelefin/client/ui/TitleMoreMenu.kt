package app.zelefin.client.ui

import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.OpenInNew
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.ThumbDown
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.ClosedCaption
import androidx.compose.material.icons.outlined.ConnectedTv
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.Download
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.GraphicEq
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.Layers
import androidx.compose.material.icons.outlined.LiveTv
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.PlaylistAdd
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.RemoveCircleOutline
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.StopCircle
import androidx.compose.material.icons.outlined.ThumbDown
import androidx.compose.material.icons.outlined.ThumbUp
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material.icons.outlined.WatchLater
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import android.content.Intent
import android.net.Uri
import app.zelefin.client.LanguageTrack
import app.zelefin.client.PlaybackLaunchOptions
import app.zelefin.client.PlaybackQuality
import app.zelefin.client.plugins.JellyfinEnhancedHomeHide
import app.zelefin.client.plugins.JellyfinEnhancedHomeSurface
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import kotlinx.coroutines.launch

enum class TitleMenuContext { Featured, ContinueWatching, NextUp, Episode, Detail }

private enum class TitleMorePage(val title: String) {
    Root("More"),
    Quality("Quality"),
    Audio("Select Audio"),
    Subtitles("Select Subtitles"),
}

internal data class MenuNotice(val title: String, val message: String)

data class TitleMoreRequest(
    val item: MediaItem,
    val context: TitleMenuContext,
    val anchor: Rect,
)

@Composable
internal fun TitleMoreOverlay(
    request: TitleMoreRequest?,
    onDismiss: () -> Unit,
    onPlay: (MediaItem) -> Unit,
    onOpen: (MediaItem) -> Unit,
    onToggleWatched: (MediaItem) -> Unit,
    onToggleFavorite: (MediaItem) -> Unit,
    onToggleWatchlist: ((MediaItem) -> Unit)? = null,
    onToggleLike: ((MediaItem) -> Unit)? = null,
    onToggleDislike: ((MediaItem) -> Unit)? = null,
    onIdentify: ((MediaItem) -> Unit)? = null,
    onEditMetadata: ((MediaItem) -> Unit)? = null,
    onDownloadSeason: ((MediaItem) -> Unit)? = null,
    isSiloServer: Boolean = false,
    skipCinemaIntros: Boolean = false,
    onToggleSkipCinema: () -> Unit = {},
    onCollections: (() -> Unit)? = null,
    playlists: Boolean = false,
    note: MenuNotice? = null,
    onDismissNote: () -> Unit = {},
    onAddSubtitles: ((MediaItem) -> Unit)? = null,
    onHideFromHome: ((MediaItem, TitleMenuContext) -> Unit)? = null,
    isAdmin: Boolean = false,
    onPlayElsewhere: ((MediaItem) -> Unit)? = null,
    onSyncPlay: ((MediaItem) -> Unit)? = null,
    onRefreshMetadata: (suspend (MediaItem) -> Unit)? = null,
    onEditImages: ((MediaItem) -> Unit)? = null,
    onDeleteFromLibrary: (suspend (MediaItem) -> Unit)? = null,
    /** Opens the title's versions where the menu was, for a title with more than one file. */
    onChooseVersion: ((MediaItem, Rect) -> Unit)? = null,
    launchOptions: PlaybackLaunchOptions = PlaybackLaunchOptions(),
    onLaunchOptions: (PlaybackLaunchOptions) -> Unit = {},
    loadStreamTracks: (suspend (MediaItem, String?) -> Pair<List<LanguageTrack>, List<LanguageTrack>>)? = null,
) {
    val haze = LocalZelefinHaze.current
    PresentZelefinOverlay(visible = (request != null || note != null) && haze != null) {
        val hazeState = haze ?: return@PresentZelefinOverlay
        val current = request
        var menuNote by remember(current?.item?.id, current?.anchor) { mutableStateOf<MenuNotice?>(null) }
        var actionNote by remember(current?.item?.id, current?.anchor) { mutableStateOf<MenuNotice?>(null) }
        var confirmDelete by remember(current?.item?.id, current?.anchor) { mutableStateOf(false) }
        var working by remember(current?.item?.id, current?.anchor) { mutableStateOf(false) }
        var downloadRemoval by remember(current?.item?.id, current?.anchor) { mutableStateOf<MediaItem?>(null) }
        val scope = rememberCoroutineScope()
        val showing = note ?: menuNote
        val finished = actionNote
        if (finished != null && note == null) {
            ZelefinGlassAlert(
                hazeState = hazeState,
                title = finished.title,
                message = finished.message,
                onDismiss = {
                    actionNote = null
                    onDismiss()
                },
            )
        } else if (confirmDelete && current != null && onDeleteFromLibrary != null && note == null) {
            ZelefinGlassConfirm(
                hazeState = hazeState,
                title = "Delete this title from the library?",
                message = "The server will remove this item and its files. This cannot be undone.",
                confirmLabel = if (working) "Deleting…" else "Delete Files",
                destructive = true,
                enabled = !working,
                onCancel = { confirmDelete = false },
                onConfirm = {
                    working = true
                    scope.launch {
                        runCatching { onDeleteFromLibrary(current.item) }
                            .onSuccess {
                                working = false
                                confirmDelete = false
                                onDismiss()
                            }
                            .onFailure { error ->
                                if (error is kotlinx.coroutines.CancellationException) throw error
                                working = false
                                confirmDelete = false
                                actionNote = MenuNotice("Couldn’t Delete", error.message ?: "Jellyfin kept this title. Try again in a moment.")
                            }
                    }
                },
            )
        } else if (showing != null) {
            ZelefinGlassAlert(
                hazeState = hazeState,
                title = showing.title,
                message = showing.message,
                onDismiss = {
                    if (note != null) onDismissNote() else menuNote = null
                },
            )
        } else if (downloadRemoval != null) {
            val removing = downloadRemoval!!
            DownloadRemovalConfirm(
                hazeState = hazeState,
                prompt = app.zelefin.client.downloads.DownloadPrompts.removal(removing),
                onConfirm = {
                    app.zelefin.client.downloads.ZelefinDownloads.remove(removing.id)
                    downloadRemoval = null
                    onDismiss()
                },
                onDismiss = { downloadRemoval = null },
            )
        } else if (current != null) {
            TitleMorePanel(
                hazeState = hazeState,
                request = current,
                isSiloServer = isSiloServer,
                skipCinemaIntros = skipCinemaIntros,
                onDismiss = onDismiss,
                onPlay = {
                    onDismiss()
                    onPlay(current.item)
                },
                onOpen = {
                    onDismiss()
                    onOpen(current.item)
                },
                onToggleWatched = {
                    onDismiss()
                    onToggleWatched(current.item)
                },
                onDownload = {
                    val target = app.zelefin.client.downloads.DownloadEligibility.playableItem(current.item)
                    when (app.zelefin.client.downloads.ZelefinDownloads.state.value.control(current.item)) {
                        app.zelefin.client.downloads.DownloadControlState.Idle -> {
                            if (target != null) startDownload(target)
                            onDismiss()
                        }
                        is app.zelefin.client.downloads.DownloadControlState.Downloading -> {
                            app.zelefin.client.downloads.ZelefinDownloads.pause(current.item)
                            onDismiss()
                        }
                        is app.zelefin.client.downloads.DownloadControlState.Paused -> {
                            app.zelefin.client.downloads.ZelefinDownloads.resume(current.item)
                            onDismiss()
                        }
                        app.zelefin.client.downloads.DownloadControlState.Downloaded -> downloadRemoval = target
                        app.zelefin.client.downloads.DownloadControlState.Unavailable -> Unit
                    }
                },
                onDownloadSeason = if (
                    onDownloadSeason != null &&
                    (current.item.kind == MediaKind.Series || current.item.kind == MediaKind.Season)
                ) {
                    {
                        onDismiss()
                        onDownloadSeason.invoke(current.item)
                    }
                } else {
                    null
                },
                onToggleFavorite = {
                    onDismiss()
                    onToggleFavorite(current.item)
                },
                onToggleWatchlist = onToggleWatchlist?.let { toggle ->
                    {
                        onDismiss()
                        toggle(current.item)
                    }
                },
                onToggleLike = onToggleLike?.let { toggle ->
                    {
                        onDismiss()
                        toggle(current.item)
                    }
                },
                onToggleDislike = onToggleDislike?.let { toggle ->
                    {
                        onDismiss()
                        toggle(current.item)
                    }
                },
                onToggleSkipCinema = onToggleSkipCinema,
                launchOptions = launchOptions,
                onLaunchOptions = onLaunchOptions,
                loadStreamTracks = loadStreamTracks,
                onCollections = onCollections,
                playlists = playlists,
                onAddSubtitles = onAddSubtitles?.let { add ->
                    {
                        onDismiss()
                        add(current.item)
                    }
                },
                onHideFromHome = onHideFromHome?.takeIf {
                    current.context == TitleMenuContext.ContinueWatching || current.context == TitleMenuContext.NextUp
                }?.let { hide ->
                    {
                        onDismiss()
                        hide(current.item, current.context)
                    }
                },
                isAdmin = isAdmin,
                onPlayElsewhere = onPlayElsewhere?.let { open ->
                    {
                        onDismiss()
                        open(current.item)
                    }
                },
                onSyncPlay = onSyncPlay?.let { open ->
                    {
                        onDismiss()
                        open(current.item)
                    }
                },
                onRefreshMetadata = onRefreshMetadata?.let { refresh ->
                    {
                        if (!working) {
                            working = true
                            scope.launch {
                                actionNote = runCatching { refresh(current.item) }.fold(
                                    onSuccess = { MenuNotice("Refreshing Metadata", "The server is refreshing this title. New details appear in a moment.") },
                                    onFailure = { error ->
                                        if (error is kotlinx.coroutines.CancellationException) throw error
                                        MenuNotice("Couldn’t Refresh", error.message ?: "The server didn’t accept the refresh. Try again in a moment.")
                                    },
                                )
                                working = false
                            }
                        }
                    }
                },
                onIdentify = onIdentify?.let { open ->
                    {
                        onDismiss()
                        open(current.item)
                    }
                },
                onEditMetadata = onEditMetadata?.let { open ->
                    {
                        onDismiss()
                        open(current.item)
                    }
                },
                onEditImages = onEditImages?.let { open ->
                    {
                        onDismiss()
                        open(current.item)
                    }
                },
                onDeleteFromLibrary = onDeleteFromLibrary?.let { { confirmDelete = true } },
                onChooseVersion = onChooseVersion?.takeIf { current.item.versions.size > 1 }?.let { choose ->
                    { choose(current.item, current.anchor) }
                },
            )
        }
    }
}

@Composable
private fun TitleMorePanel(
    hazeState: ZelefinHazeState,
    request: TitleMoreRequest,
    isSiloServer: Boolean,
    skipCinemaIntros: Boolean,
    onDismiss: () -> Unit,
    onPlay: () -> Unit,
    onOpen: () -> Unit,
    onToggleWatched: () -> Unit,
    onDownload: () -> Unit,
    onDownloadSeason: (() -> Unit)? = null,
    onToggleFavorite: () -> Unit,
    onToggleWatchlist: (() -> Unit)? = null,
    onToggleLike: (() -> Unit)? = null,
    onToggleDislike: (() -> Unit)? = null,
    onToggleSkipCinema: () -> Unit,
    onCollections: (() -> Unit)?,
    playlists: Boolean = false,
    onAddSubtitles: (() -> Unit)?,
    onHideFromHome: (() -> Unit)?,
    isAdmin: Boolean = false,
    onPlayElsewhere: (() -> Unit)? = null,
    onSyncPlay: (() -> Unit)? = null,
    onRefreshMetadata: (() -> Unit)? = null,
    onIdentify: (() -> Unit)? = null,
    onEditMetadata: (() -> Unit)? = null,
    onEditImages: (() -> Unit)? = null,
    onDeleteFromLibrary: (() -> Unit)? = null,
    onChooseVersion: (() -> Unit)? = null,
    launchOptions: PlaybackLaunchOptions = PlaybackLaunchOptions(),
    onLaunchOptions: (PlaybackLaunchOptions) -> Unit = {},
    loadStreamTracks: (suspend (MediaItem, String?) -> Pair<List<LanguageTrack>, List<LanguageTrack>>)? = null,
) {
    val item = request.item
    val showGoTo = request.context != TitleMenuContext.Episode
    val library = request.context == TitleMenuContext.Detail
    val showRemote = library && !isSiloServer
    val showSync = showRemote && item.kind.usesVideoPlayer && onSyncPlay != null
    val showRefresh = isAdmin && onRefreshMetadata != null
    val showAdminRemote = isAdmin && showRemote
    val showAdmin = showRefresh || showAdminRemote
    val playbackMenus = library && (item.kind == MediaKind.Movie || item.kind == MediaKind.Episode)
    var page by remember(request.item.id, request.anchor) { mutableStateOf(TitleMorePage.Root) }
    var options by remember(request.item.id, request.anchor) { mutableStateOf(launchOptions) }
    var audioTracks by remember(request.item.id, options.mediaSourceId) { mutableStateOf<List<LanguageTrack>>(emptyList()) }
    var subtitleTracks by remember(request.item.id, options.mediaSourceId) { mutableStateOf<List<LanguageTrack>>(emptyList()) }
    var tracksLoaded by remember(request.item.id, options.mediaSourceId) { mutableStateOf(false) }
    LaunchedEffect(request.item.id, options.mediaSourceId, playbackMenus, loadStreamTracks) {
        if (!playbackMenus || loadStreamTracks == null) return@LaunchedEffect
        tracksLoaded = false
        val loaded = runCatching { loadStreamTracks(item, options.mediaSourceId) }.getOrNull()
        audioTracks = loaded?.first.orEmpty()
        subtitleTracks = loaded?.second.orEmpty()
        tracksLoaded = true
    }
    fun commit(next: PlaybackLaunchOptions) {
        options = next
        onLaunchOptions(next)
    }
    val screenHeight = LocalConfiguration.current.screenHeightDp.dp
    AnchoredMenuFrame(
        request.anchor,
        alignTrailing = true,
        onDismiss = onDismiss,
        clearBottom = dockContentReserve(),
    ) {
        Column(
            Modifier
                .zelefinGlassChrome(hazeState, ZelefinMenuShape)
                .clickable(indication = null, interactionSource = remember { MutableInteractionSource() }) {}
                .heightIn(max = screenHeight - 24.dp)
                .verticalScroll(rememberScrollState())
                .zelefinMenuWidth()
                .padding(vertical = 10.dp),
        ) {
            if (item.isYouTube) {
                YouTubeMoreRows(
                    item = item,
                    showGoTo = showGoTo,
                    showRemote = showRemote,
                    showSync = showSync,
                    showRefresh = showRefresh,
                    isSiloServer = isSiloServer,
                    onPlay = onPlay,
                    onOpen = onOpen,
                    onToggleWatched = onToggleWatched,
                    onDownload = onDownload,
                    onToggleFavorite = onToggleFavorite,
                    onToggleWatchlist = onToggleWatchlist,
                    onHideFromHome = onHideFromHome,
                    onPlayElsewhere = onPlayElsewhere,
                    onSyncPlay = onSyncPlay,
                    onRefreshMetadata = onRefreshMetadata,
                )
                return@Column
            }
            // Detail More matches iOS TitleUserActions + TitlePlaybackMenus — no Play / Go to / Watched / Download.
            if (library) {
                if (page != TitleMorePage.Root) {
                    MoreRow(
                        page.title,
                        Icons.AutoMirrored.Outlined.ArrowBack,
                        onClick = { page = TitleMorePage.Root },
                        dismissOnClick = false,
                    )
                    MenuHairline()
                }
                when (page) {
                    TitleMorePage.Root -> {
                        MoreRow(
                            if (item.isFavorite) "Remove from Favorites" else "Add to Favorites",
                            if (item.isFavorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                            onToggleFavorite,
                        )
                        if (onToggleWatchlist != null && !isSiloServer) {
                            MoreRow(
                                if (item.isWatchlisted) "Remove from Watchlist" else "Add to Watchlist",
                                Icons.Outlined.PlaylistAdd,
                                onToggleWatchlist,
                            )
                        }
                        if (onToggleLike != null && !isSiloServer) {
                            MoreRow(
                                if (item.likes == true) "Liked" else "Like",
                                if (item.likes == true) Icons.Filled.ThumbUp else Icons.Outlined.ThumbUp,
                                onToggleLike,
                            )
                            if (onToggleDislike != null) {
                                MoreRow(
                                    if (item.likes == false) "Disliked" else "Dislike",
                                    if (item.likes == false) Icons.Filled.ThumbDown else Icons.Outlined.ThumbDown,
                                    onToggleDislike,
                                )
                            }
                        }
                        if (onCollections != null) {
                            MoreRow(if (playlists) "Add to Playlist…" else "Add to Collection…", Icons.Outlined.Folder, onClick = onCollections)
                        }
                        if (showRemote && onPlayElsewhere != null) {
                            MoreRow("Play on Another Device…", Icons.Outlined.ConnectedTv, onClick = onPlayElsewhere)
                        }
                        if (showSync) {
                            val evey = viewModel<app.zelefin.client.ZelefinModel>().state.value.isEveyServer
                            MoreRow(if (evey) "Watch Together…" else "Play in SyncPlay…", Icons.Outlined.Groups, onClick = { onSyncPlay?.invoke() })
                        }
                        if (showAdmin) {
                            MenuHairline()
                            if (showRefresh) {
                                MoreRow("Refresh Metadata", Icons.Outlined.Refresh, dismissOnClick = false, onClick = { onRefreshMetadata?.invoke() })
                            }
                            if (showAdminRemote) {
                                if (onIdentify != null) {
                                    MoreRow("Identify…", Icons.Outlined.Search, onClick = onIdentify)
                                }
                                if (onEditMetadata != null) {
                                    MoreRow("Edit Metadata…", Icons.Outlined.Image, onClick = onEditMetadata)
                                }
                                MoreRow("Edit Images…", Icons.Outlined.Image, onClick = { onEditImages?.invoke() })
                                MoreRow(
                                    "Delete from Library…",
                                    Icons.Outlined.Delete,
                                    onClick = { onDeleteFromLibrary?.invoke() },
                                    destructive = true,
                                )
                            }
                        }
                        if (playbackMenus) {
                            MenuHairline()
                            if (onChooseVersion != null) {
                                MoreRow("Version", Icons.Outlined.Layers, onChooseVersion)
                            }
                            if (!isSiloServer) {
                                MoreRow(
                                    "Skip Cinema Intros",
                                    if (skipCinemaIntros) Icons.Outlined.Check else null,
                                    onClick = onToggleSkipCinema,
                                    dismissOnClick = false,
                                )
                            }
                            val quality = options.quality ?: PlaybackQuality.Auto
                            MoreRow(
                                "Quality",
                                Icons.Outlined.Tune,
                                onClick = { page = TitleMorePage.Quality },
                                dismissOnClick = false,
                                detail = quality.title,
                            )
                            val audioTitle = audioTracks.firstOrNull {
                                it.index == options.audioIndex || (options.audioIndex == null && it.isSelected)
                            }?.title?.ifBlank { null } ?: if (tracksLoaded && audioTracks.isEmpty()) "No audio tracks" else "Default"
                            MoreRow(
                                "Select Audio",
                                Icons.Outlined.GraphicEq,
                                onClick = { page = TitleMorePage.Audio },
                                dismissOnClick = false,
                                detail = audioTitle,
                            )
                            val context = androidx.compose.ui.platform.LocalContext.current
                            val device = app.zelefin.client.plugins.DeviceSubtitles.entries(context, request.item)
                            val deviceChoice = app.zelefin.client.plugins.DeviceSubtitles.choices[request.item.id]
                            val deviceShown = device.firstOrNull { it.id == deviceChoice } ?: device.firstOrNull().takeIf { deviceChoice != "" }
                            val subtitleTitle = when {
                                options.subtitlesDisabled -> "Off"
                                deviceShown != null -> "On Device: ${deviceShown.name}"
                                else -> subtitleTracks.firstOrNull {
                                    it.index == options.subtitleIndex || (options.subtitleIndex == null && it.isSelected)
                                }?.title?.ifBlank { null } ?: if (tracksLoaded && subtitleTracks.isEmpty()) "No subtitles" else "Off"
                            }
                            MoreRow(
                                "Select Subtitles",
                                Icons.Outlined.ClosedCaption,
                                onClick = { page = TitleMorePage.Subtitles },
                                dismissOnClick = false,
                                detail = subtitleTitle,
                            )
                            if (onAddSubtitles != null) {
                                MoreRow("Add Subtitles", Icons.Outlined.ClosedCaption, onAddSubtitles)
                            }
                        }
                    }
                    TitleMorePage.Quality -> {
                        PlaybackQuality.entries.forEach { option ->
                            val selected = (options.quality ?: PlaybackQuality.Auto) == option
                            MoreRow(
                                option.title,
                                if (selected) Icons.Outlined.Check else null,
                                onClick = {
                                    commit(options.copy(quality = option))
                                    page = TitleMorePage.Root
                                },
                                dismissOnClick = false,
                            )
                        }
                    }
                    TitleMorePage.Audio -> {
                        if (!tracksLoaded) {
                            MoreRow("Loading…", null, onClick = {}, dismissOnClick = false)
                        } else if (audioTracks.isEmpty()) {
                            MoreRow("No audio tracks", null, onClick = {}, dismissOnClick = false)
                        } else {
                            audioTracks.forEach { track ->
                                val selected = options.audioIndex == track.index ||
                                    (options.audioIndex == null && track.isSelected)
                                MoreRow(
                                    track.title.ifBlank { "Track ${track.index}" },
                                    if (selected) Icons.Outlined.Check else null,
                                    onClick = {
                                        commit(options.copy(audioIndex = track.index))
                                        page = TitleMorePage.Root
                                    },
                                    dismissOnClick = false,
                                )
                            }
                        }
                    }
                    TitleMorePage.Subtitles -> {
                        val offSelected = options.subtitlesDisabled
                        val context = androidx.compose.ui.platform.LocalContext.current
                        val device = app.zelefin.client.plugins.DeviceSubtitles.entries(context, request.item)
                        val choices = app.zelefin.client.plugins.DeviceSubtitles.choices
                        val deviceChoice = choices[request.item.id]
                        val deviceShown = device.firstOrNull { it.id == deviceChoice } ?: device.firstOrNull().takeIf { deviceChoice != "" }
                        MoreRow(
                            "Off",
                            if (offSelected) Icons.Outlined.Check else null,
                            onClick = {
                                choices[request.item.id] = ""
                                commit(options.copy(subtitlesDisabled = true, subtitleIndex = null))
                                page = TitleMorePage.Root
                            },
                            dismissOnClick = false,
                        )
                        device.forEach { entry ->
                            MoreRow(
                                "On Device: ${entry.name}",
                                if (!offSelected && deviceShown?.id == entry.id) Icons.Outlined.Check else null,
                                onClick = {
                                    choices[request.item.id] = entry.id
                                    commit(options.copy(subtitlesDisabled = false, subtitleIndex = null))
                                    page = TitleMorePage.Root
                                },
                                dismissOnClick = false,
                            )
                        }
                        if (!tracksLoaded) {
                            MoreRow("Loading…", null, onClick = {}, dismissOnClick = false)
                        } else if (subtitleTracks.isEmpty() && device.isEmpty()) {
                            MoreRow("No subtitles", null, onClick = {}, dismissOnClick = false)
                        } else {
                            subtitleTracks.forEach { track ->
                                val selected = !options.subtitlesDisabled && deviceShown == null &&
                                    (options.subtitleIndex == track.index || (options.subtitleIndex == null && track.isSelected))
                                MoreRow(
                                    track.title.ifBlank { "Track ${track.index}" },
                                    if (selected) Icons.Outlined.Check else null,
                                    onClick = {
                                        choices[request.item.id] = ""
                                        commit(options.copy(subtitlesDisabled = false, subtitleIndex = track.index))
                                        page = TitleMorePage.Root
                                    },
                                    dismissOnClick = false,
                                )
                            }
                        }
                    }
                }
                return@Column
            }
            MoreRow(if (item.kind == MediaKind.Episode) "Play Episode" else "Play", Icons.Filled.PlayArrow, onPlay)
            if (showGoTo) {
                val show = item.kind == MediaKind.Episode || item.kind == MediaKind.Season || item.kind == MediaKind.Series
                MoreRow(if (show) "Go to Show" else "Go to Movie", if (show) Icons.Outlined.LiveTv else Icons.Outlined.Movie, onOpen)
            }
            MoreRow(
                if (item.isWatched) "Mark as Unwatched" else "Mark as Watched",
                if (item.isWatched) Icons.Outlined.VisibilityOff else Icons.Outlined.CheckCircle,
                onToggleWatched,
            )
            val downloadControl = app.zelefin.client.downloads.ZelefinDownloads.state.collectAsState().value.control(item)
            if (downloadControl != app.zelefin.client.downloads.DownloadControlState.Unavailable) {
                MoreRow(
                    downloadControl.menuTitle,
                    when (downloadControl) {
                        is app.zelefin.client.downloads.DownloadControlState.Downloading -> Icons.Outlined.StopCircle
                        is app.zelefin.client.downloads.DownloadControlState.Paused -> Icons.Outlined.Download
                        app.zelefin.client.downloads.DownloadControlState.Downloaded -> Icons.Filled.CheckCircle
                        else -> Icons.Outlined.Download
                    },
                    onDownload,
                )
            }
            if (onChooseVersion != null) {
                MoreRow("Version…", Icons.Outlined.Layers, onChooseVersion)
            }
            if (onDownloadSeason != null) {
                MoreRow(
                    if (item.kind == MediaKind.Season) "Download Season" else "Download Series",
                    Icons.Outlined.Download,
                    onDownloadSeason,
                )
            }
            MoreRow(
                if (item.isFavorite) "Remove from Favorites" else "Add to Favorites",
                if (item.isFavorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                onToggleFavorite,
            )
            if (onToggleWatchlist != null && !isSiloServer) {
                MoreRow(
                    if (item.isWatchlisted) "Remove from Watchlist" else "Add to Watchlist",
                    Icons.Outlined.PlaylistAdd,
                    onToggleWatchlist,
                )
            }
            if (onHideFromHome != null) {
                val surface = if (request.context == TitleMenuContext.NextUp) {
                    JellyfinEnhancedHomeSurface.NextUp
                } else {
                    JellyfinEnhancedHomeSurface.ContinueWatching
                }
                MoreRow(JellyfinEnhancedHomeHide.menuTitle(surface), Icons.Outlined.RemoveCircleOutline, onHideFromHome)
            }
            if (onAddSubtitles != null) {
                MoreRow("Add Subtitles", Icons.Outlined.ClosedCaption, onAddSubtitles)
            }
        }
    }
}

/**
 * TubeArchivist channels and videos: YouTube wording, Open in YouTube, and only actions that
 * hold up for a TubeArchivist-managed library (no identify, metadata edits, collections,
 * subtitle search, cinema intros, or file deletion).
 */
@Composable
private fun YouTubeMoreRows(
    item: MediaItem,
    showGoTo: Boolean,
    showRemote: Boolean,
    showSync: Boolean,
    showRefresh: Boolean,
    isSiloServer: Boolean,
    onPlay: () -> Unit,
    onOpen: () -> Unit,
    onToggleWatched: () -> Unit,
    onDownload: () -> Unit,
    onToggleFavorite: () -> Unit,
    onToggleWatchlist: (() -> Unit)?,
    onHideFromHome: (() -> Unit)?,
    onPlayElsewhere: (() -> Unit)?,
    onSyncPlay: (() -> Unit)?,
    onRefreshMetadata: (() -> Unit)?,
) {
    val context = LocalContext.current
    val channel = item.kind == MediaKind.Series
    MoreRow(
        when {
            channel -> "Play Latest"
            item.showsResumeProgress -> "Resume"
            else -> "Play"
        },
        Icons.Filled.PlayArrow,
        onPlay,
    )
    if (showGoTo && !channel) MoreRow("Go to Channel", Icons.Outlined.AccountCircle, onOpen)
    MoreRow(
        when {
            channel && item.isWatched -> "Mark Channel as Unwatched"
            channel -> "Mark Channel as Watched"
            item.isWatched -> "Mark as Unwatched"
            else -> "Mark as Watched"
        },
        if (item.isWatched) Icons.Outlined.VisibilityOff else Icons.Outlined.CheckCircle,
        onToggleWatched,
    )
    if (!channel) {
        val downloadControl = app.zelefin.client.downloads.ZelefinDownloads.state.collectAsState().value.control(item)
        if (downloadControl != app.zelefin.client.downloads.DownloadControlState.Unavailable) {
            MoreRow(
                when (downloadControl) {
                    app.zelefin.client.downloads.DownloadControlState.Idle -> "Download Video"
                    else -> downloadControl.menuTitle
                },
                when (downloadControl) {
                    is app.zelefin.client.downloads.DownloadControlState.Downloading -> Icons.Outlined.StopCircle
                    app.zelefin.client.downloads.DownloadControlState.Downloaded -> Icons.Filled.CheckCircle
                    else -> Icons.Outlined.Download
                },
                onDownload,
            )
        }
    }
    MoreRow(
        if (item.isFavorite) "Remove from Favorites" else "Add to Favorites",
        if (item.isFavorite) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
        onToggleFavorite,
    )
    if (!channel && onToggleWatchlist != null && !isSiloServer) {
        MoreRow(
            if (item.isWatchlisted) "Remove from Watch Later" else "Save to Watch Later",
            Icons.Outlined.WatchLater,
            onToggleWatchlist,
        )
    }
    if (onHideFromHome != null) MoreRow("Hide from Continue Watching", Icons.Outlined.RemoveCircleOutline, onHideFromHome)
    item.youTubeUrl?.let { url ->
        MoreRow("Open in YouTube", Icons.AutoMirrored.Outlined.OpenInNew, {
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
        })
    }
    if (!channel && showRemote) {
        MoreRow("Play on Another Device…", Icons.Outlined.ConnectedTv, onClick = { onPlayElsewhere?.invoke() })
    }
    if (!channel && showSync) {
        MoreRow("Watch Together…", Icons.Outlined.Groups, onClick = { onSyncPlay?.invoke() })
    }
    if (showRefresh) {
        MenuHairline()
        MoreRow("Refresh from TubeArchivist", Icons.Outlined.Refresh, dismissOnClick = false, onClick = { onRefreshMetadata?.invoke() })
    }
}

@Composable
internal fun MenuHairline() {
    Box(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 4.dp)
            .height(0.5.dp)
            .background(MaterialTheme.colorScheme.outline),
    )
}

@Composable
internal fun MoreRow(
    title: String,
    icon: ImageVector?,
    onClick: () -> Unit,
    destructive: Boolean = false,
    dismissOnClick: Boolean = true,
    detail: String? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val run = LocalMenuAction.current
    val textTint = if (destructive) IOSColors.red else Color.White
    val iconTint = textTint
    Row(
        Modifier
            .fillMaxWidth()
            .then(if (detail == null) Modifier.height(44.dp) else Modifier.heightIn(min = 44.dp))
            .padding(horizontal = 4.dp)
            .clip(RoundedCornerShape(22.dp))
            .background(if (pressed) Color.White.copy(alpha = 0.12f) else Color.Transparent)
            .clickable(interactionSource = interaction, indication = null) {
                if (dismissOnClick) run(onClick) else onClick()
            }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(20.dp), contentAlignment = Alignment.Center) {
            if (icon != null) {
                Icon(icon, contentDescription = null, tint = iconTint, modifier = Modifier.size(20.dp))
            }
        }
        Spacer(Modifier.width(12.dp))
        if (detail == null) {
            Text(
                title,
                color = textTint,
                fontFamily = ZelefinFont,
                fontSize = 17.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
        } else {
            Column(Modifier.weight(1f).padding(vertical = 7.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, color = textTint, fontFamily = ZelefinFont, fontSize = 16.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(
                    detail,
                    color = Color.White.copy(alpha = 0.6f),
                    fontFamily = ZelefinFont,
                    fontSize = 13.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

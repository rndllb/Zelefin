package app.zelefin.client.ui

import androidx.compose.foundation.border
import app.zelefin.client.evey.installedPlugins
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.filled.ArrowCircleDown
import androidx.compose.material.icons.filled.DragHandle
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.Photo
import androidx.compose.material.icons.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.Subscriptions
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.ViewModule
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.PullToRefreshDefaults
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import kotlinx.coroutines.delay
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.res.stringResource
import app.zelefin.client.R
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.core.graphics.ColorUtils
import app.zelefin.client.CatalogBrowseQuery
import app.zelefin.client.LibraryCounts
import app.zelefin.client.LibraryGenre
import app.zelefin.client.LibraryKind
import app.zelefin.client.LibraryLayout
import app.zelefin.client.LibraryPageBlock
import app.zelefin.client.LibraryRoom
import app.zelefin.client.LibraryRoute
import app.zelefin.client.ZelefinUiState
import app.zelefin.client.formatCount
import app.zelefin.client.libraryTabRooms
import app.zelefin.core.ArtworkUrls
import app.zelefin.core.MediaItem
import app.zelefin.core.SavedSession
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

private val HeaderRowHeight = 59.dp
private val RoomStride = 84.dp

@Composable
fun LibraryTabPage(
    state: ZelefinUiState,
    bottomInset: Dp,
    onOpen: (MediaItem) -> Unit,
    onRoute: (LibraryRoute) -> Unit,
    onBack: () -> Unit,
    onQuery: (LibraryRoute, CatalogBrowseQuery) -> Unit,
    onRefresh: (LibraryRoute) -> Unit,
    onOverviewRefresh: () -> Unit,
    refreshing: Boolean,
    onFilters: (LibraryRoute) -> Unit,
    onLayout: (LibraryLayout) -> Unit,
    onResetLayout: () -> Unit,
    onCoversDock: (Boolean) -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
    onRandom: suspend () -> Unit = {},
    onLoadStats: suspend ((Pair<List<app.zelefin.client.WatchRecord>, app.zelefin.client.WatchLibraryTotals>) -> Unit) -> Pair<List<app.zelefin.client.WatchRecord>, app.zelefin.client.WatchLibraryTotals> = { emptyList<app.zelefin.client.WatchRecord>() to app.zelefin.client.WatchLibraryTotals() },
) {
    val motion = rememberZelefinPush(state.libraryPath) { from, to ->
        when {
            to.size > from.size -> ZelefinPushRelation.Push
            to.size < from.size -> ZelefinPushRelation.Pop
            else -> ZelefinPushRelation.None
        }
    }
    ZelefinPush(motion) { path ->
        when (val route = path.lastOrNull()) {
            null -> LibraryHome(
                state, bottomInset, refreshing, onOverviewRefresh, onRoute, onOpen, onLayout, onResetLayout, onCoversDock, onProfile, onSessions, onSettings, onSignOut, onRandom, onLoadStats,
            )
            LibraryRoute.Genres -> GenresPage(state.libraryOverview.genres, state.libraryOverview.genresLoading, bottomInset, onBack) {
                onRoute(LibraryRoute.Genre(it))
            }
            LibraryRoute.Downloaded -> DownloadedPage(state.session, bottomInset, onBack, onOpen)
            LibraryRoute.Stats -> StatsPage(bottomInset, onBack, onLoadStats)
            else -> {
                val grid = state.libraryGrids[route] ?: app.zelefin.client.LibraryGridState()
                CatalogBrowsePage(
                    title = route.title,
                    items = grid.items,
                    query = grid.query,
                    options = grid.filters,
                    session = state.session,
                    refreshing = grid.refreshing,
                    loading = grid.loading,
                    bottomInset = bottomInset,
                    onOpen = onOpen,
                    onRefresh = { onRefresh(route) },
                    onQuery = { onQuery(route, it) },
                    onLoadFilters = { onFilters(route) },
                    onCoversDock = onCoversDock,
                    onProfile = onProfile,
                    onSessions = onSessions,
                    onSettings = onSettings,
                    onSignOut = onSignOut,
                    onBack = onBack,
                    emptyMessage = when (route) {
                        LibraryRoute.Favorites -> "Titles you favorite will show up here."
                        LibraryRoute.Watchlist -> "Titles you add to Watchlist will show up here."
                        else -> "Titles from this library will show up here."
                    },
                )
            }
        }
    }
}

@Composable
@OptIn(ExperimentalMaterial3Api::class)
private fun LibraryHome(
    state: ZelefinUiState,
    bottomInset: Dp,
    refreshing: Boolean,
    onRefresh: () -> Unit,
    onRoute: (LibraryRoute) -> Unit,
    onOpen: (MediaItem) -> Unit,
    onLayout: (LibraryLayout) -> Unit,
    onResetLayout: () -> Unit,
    onCoversDock: (Boolean) -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
    onRandom: suspend () -> Unit,
    onLoadStats: suspend ((Pair<List<app.zelefin.client.WatchRecord>, app.zelefin.client.WatchLibraryTotals>) -> Unit) -> Pair<List<app.zelefin.client.WatchRecord>, app.zelefin.client.WatchLibraryTotals>,
) {
    var arranging by remember { mutableStateOf(false) }
    val model: app.zelefin.client.ZelefinModel = viewModel()
    val sheet = rememberZelefinSheet(if (arranging) Unit else null)
    val silo = state.isSiloServer
    val eligible = state.libraries.libraryTabRooms(silo)
    val layout = state.libraryLayout
    val rooms = layout.displayed(eligible)
    val overview = state.libraryOverview
    // The Watchlist is a server playlist, and Silo serves no playlists.
    val jumps = listOf(LibraryPageBlock.Favorites, LibraryPageBlock.Watchlist, LibraryPageBlock.Genres)
        .filter { it !in layout.hiddenBlocks && !(silo && it == LibraryPageBlock.Watchlist) }
    val collections = if (LibraryPageBlock.Collections in layout.hiddenBlocks) emptyList() else overview.collections.take(12)
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val headerHeight = statusTop + HeaderRowHeight
    var headerVisible by remember { mutableStateOf(true) }

    DisposableEffect(Unit) {
        onDispose { onCoversDock(false) }
    }
    LaunchedEffect(sheet.displayed) { onCoversDock(sheet.displayed != null) }
    BackHandler(enabled = sheet.displayed != null) { arranging = false }

    Box(Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalGlassDiscsCovered provides (sheet.displayed != null)) {
            Box(Modifier.fillMaxSize().zelefinSheetBackdrop(sheet.progress)) {
                when {
                    state.libraries.isEmpty() && state.librariesLoading -> {
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            SkeletonGrid()
                        }
                    }
                    state.libraries.isEmpty() && state.message != null -> {
                        Column(
                            Modifier.fillMaxSize().padding(top = headerHeight + 40.dp, start = 32.dp, end = 32.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            Text(stringResource(R.string.alert_couldnt_load_library), color = Color.White, fontFamily = ZelefinFont, fontWeight = FontWeight.Bold, fontSize = 22.sp)
                            Spacer(Modifier.height(8.dp))
                            Text(state.message, color = ZelefinMuted, fontSize = 16.sp)
                        }
                    }
                    else -> {
                        val listState = rememberLazyListState()
                        val largeScreen = LocalConfiguration.current.isLargeScreen()
                        val refreshState = rememberPullToRefreshState()
                        var previousOffset by remember { mutableIntStateOf(0) }
                        val counts = overview.counts?.takeIf { it.total > 0 }
                        // Strip always includes Downloaded, so it stays even without stats/jumps.
                        LaunchedEffect(counts, jumps) {
                            if (listState.firstVisibleItemIndex == 1 && listState.firstVisibleItemScrollOffset == 0) {
                                listState.scrollToItem(0)
                            }
                        }
                        LaunchedEffect(listState) {
                            snapshotFlow { listState.firstVisibleItemIndex * 100_000 + listState.firstVisibleItemScrollOffset }
                                .collect { offset ->
                                    val delta = offset - previousOffset
                                    previousOffset = offset
                                    headerVisible = when {
                                        offset <= 40 -> true
                                        delta > 12 -> false
                                        delta < -12 -> true
                                        else -> headerVisible
                                    }
                                }
                        }
                        PullToRefreshBox(
                            isRefreshing = refreshing,
                            onRefresh = onRefresh,
                            state = refreshState,
                            modifier = Modifier.fillMaxSize(),
                            indicator = {
                                PullToRefreshDefaults.Indicator(
                                    modifier = Modifier.align(Alignment.TopCenter).padding(top = headerHeight - 36.dp),
                                    isRefreshing = refreshing,
                                    state = refreshState,
                                    containerColor = Color(0xFF1C1C1E),
                                    color = ZelefinCyan,
                                )
                            },
                        ) {
                        LazyColumn(
                            state = listState,
                            contentPadding = PaddingValues(top = headerHeight, bottom = bottomInset + 32.dp),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            item(key = "overview") {
                                LibraryOverviewStrip(
                                    counts = counts,
                                    showCounts = overview.counts == null || counts != null,
                                    jumps = jumps,
                                    onRoute = onRoute,
                                )
                                Spacer(Modifier.height(16.dp))
                            }
                            if (layout.statsAbove && !layout.statsHidden) {
                                item(key = "stats-above") {
                                    LibraryStatsSection(onLoadStats) { onRoute(LibraryRoute.Stats) }
                                }
                            }
                            // A sideways row on tablets, like iPad and Apple TV; phones keep the stacked list.
                            if (largeScreen && rooms.isNotEmpty()) {
                                item(key = "rooms") {
                                    BoxWithConstraints(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
                                        // Cards too few to run past the edge widen to fill the page.
                                        val cardWidth = maxOf(460.dp, (maxWidth - 32.dp - 16.dp * (rooms.size - 1)) / rooms.size)
                                        LazyRow(
                                            contentPadding = PaddingValues(horizontal = 16.dp),
                                            horizontalArrangement = Arrangement.spacedBy(16.dp),
                                        ) {
                                            items(rooms, key = { it.id }) { room ->
                                                RoomBand(
                                                    room = room,
                                                    covers = overview.covers[room.id].orEmpty(),
                                                    caption = overview.roomCounts[room.id]?.caption,
                                                    session = state.session,
                                                    showsPicture = layout.cardPicture,
                                                    modifier = Modifier.width(cardWidth),
                                                ) { onRoute(LibraryRoute.Room(room)) }
                                            }
                                        }
                                    }
                                }
                            } else items(rooms, key = { "room-${it.id}" }) { room ->
                                RoomBand(
                                    room = room,
                                    covers = overview.covers[room.id].orEmpty(),
                                    caption = overview.roomCounts[room.id]?.caption,
                                    session = state.session,
                                    showsPicture = layout.cardPicture,
                                    modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp),
                                ) { onRoute(LibraryRoute.Room(room)) }
                            }
                            if (!layout.statsAbove && !layout.statsHidden) {
                                item(key = "stats") {
                                    LibraryStatsSection(onLoadStats) { onRoute(LibraryRoute.Stats) }
                                }
                            }
                            if (collections.isNotEmpty()) {
                                item(key = "collections-title") {
                                    Text(stringResource(R.string.library_collections),
                                        color = Color.White,
                                        fontFamily = ZelefinFont,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 20.sp,
                                        modifier = Modifier.padding(start = 16.dp, top = 32.dp, bottom = 12.dp),
                                    )
                                }
                                item(key = "collections") {
                                    CollectionGrid(collections, state.session, onOpen)
                                }
                            }
                        }
                        }
                    }
                }
                LibraryHeader(
                    visible = headerVisible,
                    arrangeShown = sheet.displayed == null && state.libraryPath.isEmpty(),
                    session = state.session,
                    onArrange = { arranging = true },
                    onRandom = onRandom,
                    onProfile = onProfile,
                    onSessions = onSessions,
                    onSettings = onSettings,
                    onSignOut = onSignOut,
                )
                if (sheet.displayed != null) ZelefinSheetScrim(sheet.progress)
            }
        }
        if (sheet.displayed != null) {
            ZelefinSheetSurface(sheet.progress, canvas = MaterialTheme.colorScheme.surface) {
                ArrangeSheet(
                    rooms = layout.arranged(eligible),
                    layout = layout,
                    onLayout = onLayout,
                    onReset = onResetLayout,
                    onDone = { arranging = false },
                )
            }
        }
    }
}

@Composable
private fun LibraryHeader(
    visible: Boolean,
    arrangeShown: Boolean,
    session: SavedSession?,
    onArrange: () -> Unit,
    onRandom: suspend () -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
) {
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(180), label = "libraryHeader")
    val shift by animateDpAsState(if (visible) 0.dp else (-120).dp, tween(180), label = "libraryHeaderShift")
    Row(
        Modifier
            .fillMaxWidth()
            .offset(y = shift)
            .graphicsLayer { this.alpha = alpha }
            .statusBarsPadding()
            .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            stringResource(R.string.library_title),
            color = Color.White,
            fontFamily = ZelefinFont,
            fontWeight = FontWeight.Bold,
            fontSize = 34.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).pageTitle(),
        )
        Box(
            Modifier
                .size(45.dp)
                .then(
                    if (visible && arrangeShown) {
                        Modifier.zelefinRandomDiceDisc("library-random", "Pick something", onRandom)
                    } else {
                        Modifier
                    },
                ),
        )
        Spacer(Modifier.width(12.dp))
        Box(
            Modifier
                .size(45.dp)
                .then(
                    if (visible && arrangeShown) {
                        Modifier.zelefinGlassDisc("library-arrange", "Arrange Library", Icons.Filled.Menu, onArrange)
                    } else {
                        Modifier
                    },
                ),
        )
        Spacer(Modifier.width(12.dp))
        AccountAvatarMenu(session, onProfile, onSessions, onSettings, onSignOut)
    }
}

/**
 * The library's size as one quiet line (plain numbers in the accent colour, no card), then a row of equal
 * glass tiles for the shortcuts, as wide as the room cards below. The random-title dice stays in the top bar.
 */
@Composable
private fun LibraryOverviewStrip(
    counts: LibraryCounts?,
    showCounts: Boolean,
    jumps: List<LibraryPageBlock>,
    onRoute: (LibraryRoute) -> Unit,
) {
    Column(
        Modifier.padding(horizontal = 16.dp).fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        // Always there: ticking numbers while the totals load, then the real ones.
        if (showCounts) Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Bottom) {
            StatInline(counts?.movies, stringResource(R.string.tab_movies))
            StatInline(counts?.shows, stringResource(R.string.tab_shows))
            StatInline(counts?.episodes, "Episodes")
            if ((counts?.videos ?: 0) > 0) StatInline(counts?.videos, "Videos")
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            val jumpTile: @Composable (LibraryPageBlock) -> Unit = { block ->
                ShortcutTile(label = block.title, modifier = Modifier.weight(1f), onClick = {
                    onRoute(
                        when (block) {
                            LibraryPageBlock.Favorites -> LibraryRoute.Favorites
                            LibraryPageBlock.Watchlist -> LibraryRoute.Watchlist
                            else -> LibraryRoute.Genres
                        },
                    )
                }) {
                    Icon(blockIcon(block), contentDescription = null, tint = Color.White, modifier = Modifier.size(24.dp))
                }
            }
            // Same order as iOS: Favorites, Watchlist, Downloaded, then Genres.
            jumps.filter { it != LibraryPageBlock.Genres }.forEach { jumpTile(it) }
            ShortcutTile(
                label = stringResource(R.string.downloads_title),
                modifier = Modifier.weight(1f),
                onClick = { onRoute(LibraryRoute.Downloaded) },
            ) {
                Icon(Icons.Filled.ArrowCircleDown, contentDescription = null, tint = Color.White, modifier = Modifier.size(24.dp))
            }
            jumps.filter { it == LibraryPageBlock.Genres }.forEach { jumpTile(it) }
        }
    }
}

@Composable
private fun StatInline(value: Int?, label: String) {
    val shown = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(value) {
        if (value != null) {
            shown.animateTo(value.toFloat(), androidx.compose.animation.core.tween(1400, easing = androidx.compose.animation.core.FastOutSlowInEasing))
        }
    }
    // Unknown total: tick through random numbers until it arrives.
    var tick by remember { androidx.compose.runtime.mutableIntStateOf(1234) }
    LaunchedEffect(value == null) {
        while (value == null) {
            tick = kotlin.random.Random.nextInt(100, 99_999)
            delay(70)
        }
    }
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Text(
            formatCount(if (value == null) tick else Math.round(shown.value)),
            color = ZelefinCyan,
            fontFamily = ZelefinFont,
            fontWeight = FontWeight.Bold,
            fontSize = 15.sp,
            maxLines = 1,
        )
        Text(label, color = Color.White.copy(alpha = 0.6f), fontWeight = FontWeight.Medium, fontSize = 12.sp, maxLines = 1)
    }
}

/** A square glass tile: icon over a short label. Tiles in a row share its width equally. */
@Composable
private fun ShortcutTile(
    label: String,
    modifier: Modifier,
    onClick: () -> Unit,
    icon: @Composable () -> Unit,
) {
    val shape = ZelefinPosterShape
    Column(
        modifier
            .height(76.dp)
            .clip(shape)
            .zelefinLiquidGlassBackground(shape, fallback = MaterialTheme.colorScheme.surfaceContainerHigh, rimOnFallback = true)
            .clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Box(Modifier.height(26.dp), contentAlignment = Alignment.Center) { icon() }
        Spacer(Modifier.height(6.dp))
        Text(
            label,
            color = Color.White,
            fontWeight = FontWeight.SemiBold,
            fontSize = 11.sp,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
    }
}

@Composable
private fun RoomBand(
    room: LibraryRoom,
    covers: List<MediaItem>,
    caption: String?,
    session: SavedSession?,
    showsPicture: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val showsArtwork = room.kind != LibraryKind.LiveTV
    val label = caption ?: room.kind.takeIf { it != LibraryKind.Other }?.browseLabel?.takeIf { !it.equals(room.name, ignoreCase = true) }
    Box(
        modifier
            .fillMaxWidth()
            .height(168.dp)
            .posterChrome(ZelefinPosterCorner)
            .clickable(onClick = onClick),
    ) {
        val lead = covers.firstOrNull()
        // The setting is about the picture behind the name; the posters stay either way, as on iOS.
        if (!showsPicture) {
            Box(
                Modifier.fillMaxSize()
                    .background(MaterialTheme.colorScheme.surface)
                    .border(1.dp, ZelefinCyan.copy(alpha = 0.28f), RoundedCornerShape(ZelefinPosterCorner)),
            )
        } else {
            if (showsArtwork && lead != null) {
                CachedArtwork(
                    urls = washCandidates(lead, session),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            } else {
                Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceContainerHigh))
            }
            Box(
                Modifier.fillMaxSize().background(
                    Brush.horizontalGradient(
                        listOf(Color.Black.copy(alpha = 0.82f), Color.Black.copy(alpha = 0.38f), Color.Black.copy(alpha = 0.12f)),
                    ),
                ),
            )
        }
        Row(
            Modifier.fillMaxSize().padding(start = 20.dp, end = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                FitText(room.name, style = RoomNameStyle, maxLines = 2, minScale = RoomNameMinScale)
                if (label != null) {
                    FitText(label, style = RoomCaptionStyle, maxLines = 4, minScale = RoomNameMinScale)
                }
            }
            if (showsArtwork) PosterFan(room.kind, fanCovers(covers), session)
        }
    }
}

private val RoomNameStyle = TextStyle(
    color = Color.White,
    fontFamily = ZelefinFont,
    fontWeight = FontWeight.SemiBold,
    fontSize = 28.sp,
    lineHeight = 32.sp,
)
private val RoomCaptionStyle = TextStyle(
    color = Color.White.copy(alpha = 0.62f),
    fontFamily = ZelefinFont,
    fontWeight = FontWeight.Medium,
    fontSize = 15.sp,
    lineHeight = 19.sp,
)
private const val RoomNameMinScale = 0.75f
private val FanPoster = 76.dp
private val FanStep = 52.dp

private fun scaled(style: TextStyle, scale: Float) =
    style.copy(fontSize = style.fontSize * scale, lineHeight = style.lineHeight * scale)

private fun textFits(measurer: TextMeasurer, text: String, style: TextStyle, maxLines: Int, width: Int, scale: Float): Boolean {
    if (width <= 0) return false
    val layout = measurer.measure(text, scaled(style, scale), maxLines = maxLines, constraints = Constraints(maxWidth = width))
    if (layout.hasVisualOverflow) return false
    return (0 until layout.lineCount - 1).none { line ->
        val end = layout.getLineEnd(line)
        end in 1 until text.length && !text[end - 1].isWhitespace() && !text[end].isWhitespace()
    }
}

/**
 * Shrinks the text until it fits in [maxLines] without splitting a word. Short words may shrink
 * past [minScale] to [floorScale]; longer words are hyphenated at [minScale], the way iOS wraps them.
 */
@Composable
private fun FitText(text: String, style: TextStyle, maxLines: Int, minScale: Float = 0.75f, floorScale: Float = 0.6f) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints {
        val width = constraints.maxWidth
        val scale = remember(text, style, width) {
            generateSequence(1f) { it - 0.05f }
                .takeWhile { it > floorScale - 0.001f }
                .firstOrNull { textFits(measurer, text, style, maxLines, width, it) }
                ?.takeIf { it >= minScale - 0.001f || text.split(' ').all { word -> word.length <= 7 } }
        }
        Text(
            text,
            style = if (scale != null) {
                scaled(style, scale)
            } else {
                scaled(style, minScale).copy(hyphens = Hyphens.Auto, lineBreak = LineBreak.Paragraph)
            },
            maxLines = maxLines,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

private fun fanCovers(covers: List<MediaItem>): List<MediaItem> {
    val usable = covers.filter { cover ->
        !cover.usesGeneratedCollage() && (cover.primaryImageTag != null || !cover.posterUrl.isNullOrBlank())
    }
    return (if (usable.isNotEmpty()) usable else covers).take(4)
}

@Composable
private fun PosterFan(kind: LibraryKind, art: List<MediaItem>, session: SavedSession?) {
    val poster = FanPoster
    val step = FanStep
    if (art.isEmpty()) {
        Box(Modifier.size(width = poster, height = 114.dp), contentAlignment = Alignment.Center) {
            Icon(kindIcon(kind), contentDescription = null, tint = Color.White.copy(alpha = 0.34f), modifier = Modifier.size(34.dp))
        }
        return
    }
    Box(Modifier.size(width = poster + step * (art.size - 1), height = 114.dp)) {
        art.forEachIndexed { index, item ->
            Box(
                Modifier
                    .offset(x = step * index)
                    .zIndex(index.toFloat())
                    .size(width = poster, height = 114.dp)
                    .shadow(8.dp, ZelefinThumbShape)
                    .posterChrome(ZelefinThumbCorner),
            ) {
                CachedArtwork(
                    urls = artworkCandidates(item, session, landscape = false),
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().background(Color(0xFF1C1C1E)),
                )
            }
        }
    }
}

@Composable
private fun CollectionGrid(items: List<MediaItem>, session: SavedSession?, onOpen: (MediaItem) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        val count = columnCount(maxWidth)
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            items.chunked(count).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    row.forEach { item ->
                        LabeledPortrait(item.name, artworkCandidates(item, session, landscape = false), Modifier.weight(1f), item, session) { onOpen(item) }
                    }
                    repeat(count - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
internal fun LabeledPortrait(
    title: String,
    urls: List<String>,
    modifier: Modifier,
    item: MediaItem? = null,
    session: SavedSession? = null,
    onClick: () -> Unit,
) {
    Box(
        modifier
            .aspectRatio(2f / 3f)
            .posterChrome()
            .clickable(onClick = onClick),
    ) {
        if (item != null && item.usesGeneratedCollage()) {
            CollectionArtwork(item, session, title, Modifier.fillMaxSize())
        } else {
            CachedArtwork(
                urls = urls,
                contentDescription = title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surfaceContainerHigh),
            )
        }
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.82f)),
            ),
        )
        Text(
            title,
            color = Color.White,
            fontWeight = FontWeight.Bold,
            fontSize = 15.sp,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.BottomStart).padding(10.dp),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun GenresPage(
    genres: List<LibraryGenre>,
    loading: Boolean,
    bottomInset: Dp,
    onBack: () -> Unit,
    onGenre: (LibraryGenre) -> Unit,
) {
    Column(Modifier.fillMaxSize().then(if (PageBackdropPreferences.enabled) Modifier else Modifier.background(MaterialTheme.colorScheme.surface))) {
        TopAppBar(
            title = { Text(stringResource(R.string.library_genres), Modifier.pageTitle()) },
            navigationIcon = {
                IconButton(onClick = onBack) {
                    Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = stringResource(R.string.common_back))
                }
            },
            colors = TopAppBarDefaults.topAppBarColors(
                containerColor = if (PageBackdropPreferences.enabled) Color.Transparent else MaterialTheme.colorScheme.surface,
                titleContentColor = MaterialTheme.colorScheme.onSurface,
                navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
            ),
        )
        when {
            genres.isEmpty() && loading -> SkeletonGrid(Modifier.padding(top = 16.dp))
            genres.isEmpty() -> Column(
                Modifier.fillMaxSize().padding(top = 40.dp, start = 32.dp, end = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(stringResource(R.string.library_no_genres), color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.Bold, fontSize = 22.sp)
                Spacer(Modifier.height(8.dp))
                Text(stringResource(R.string.library_no_genres_body), color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 16.sp)
            }
            else -> BoxWithConstraints(Modifier.fillMaxSize()) {
                val gridState = rememberLazyGridState()
                LazyVerticalGrid(
                    state = gridState,
                    columns = GridCells.Fixed(columnCount(maxWidth - 32.dp)),
                    contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = bottomInset),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalArrangement = Arrangement.spacedBy(20.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    items(GenreOrder.shuffled(genres) { it.name }, key = { it.id }) { genre ->
                        GenreCard(genre.name, posterUrls = listOfNotNull(genre.posterUrl)) { onGenre(genre) }
                    }
                }
            }
        }
    }
}

/**
 * Genre cards lead with a big initial, so an alphabetical list repeats one letter several cards in a
 * row. This shuffles them with a seed picked at launch, so the order holds until the app relaunches.
 * Matches iOS `GenreOrder`.
 */
internal object GenreOrder {
    private val seed = Random.nextLong()

    fun <T> shuffled(items: List<T>, name: (T) -> String): List<T> = items.sortedBy { rank(name(it)) }

    /** FNV-1a over the name, started from the launch seed. */
    private fun rank(name: String): ULong =
        name.encodeToByteArray().fold(seed.toULong() xor 0xcbf29ce484222325uL) { hash, byte ->
            (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        }
}

@Composable
internal fun GenreCard(
    title: String,
    posterUrls: List<String> = emptyList(),
    aspect: Float = 2f / 3f,
    corner: Dp = ZelefinPosterCorner,
    onClick: () -> Unit,
) {
    Card(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().aspectRatio(aspect).tvFocusScale(),
        shape = RoundedCornerShape(corner),
        colors = CardDefaults.cardColors(containerColor = Color.Transparent),
        elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
    ) {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val hasPoster = posterUrls.any { it.isNotBlank() }
            val titleColor = if (hasPoster) Color.White else MaterialTheme.colorScheme.onSurface
            if (hasPoster) {
                CachedArtwork(
                    urls = posterUrls,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.matchParentSize(),
                )
                Box(
                    Modifier.matchParentSize().background(
                        Brush.verticalGradient(0.35f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.78f)),
                    ),
                )
            } else {
                GenreCardBackdrop(title, Modifier.matchParentSize())
                GenreMonogram(title, MaterialTheme.colorScheme.onSurface, cardWidth = maxWidth, cardHeight = maxHeight)
            }
            val cardWidth = maxWidth
            Column(
                Modifier.align(Alignment.BottomStart).padding(cardWidth * 0.08f),
                verticalArrangement = Arrangement.spacedBy(cardWidth * 0.05f),
            ) {
                Box(
                    Modifier
                        .size(width = cardWidth * 0.16f, height = maxOf(2.dp, cardWidth * 0.02f))
                        .background(titleColor.copy(alpha = 0.85f), CircleShape),
                )
                FitText(
                    title,
                    style = TextStyle(
                        color = titleColor,
                        fontFamily = ZelefinFont,
                        fontWeight = FontWeight.Black,
                        fontSize = (cardWidth.value * 0.17f).sp,
                        lineHeight = (cardWidth.value * 0.2f).sp,
                        shadow = Shadow(Color.Black.copy(alpha = 0.35f), Offset(0f, 4f), blurRadius = 12f),
                    ),
                    maxLines = 3,
                    minScale = 0.5f,
                    floorScale = 0.5f,
                )
            }
        }
    }
}

/** The genre's initial, oversized and bleeding off the top corner, fading out before the title. Matches iOS. */
@Composable
private fun BoxScope.GenreMonogram(title: String, glow: Color, cardWidth: Dp, cardHeight: Dp) {
    val initial = title.firstOrNull() ?: return
    Text(
        initial.uppercase(),
        style = TextStyle(
            // Light tone, not the card's own glow colour, which vanished into the background.
            brush = Brush.verticalGradient(listOf(glow.copy(alpha = 0.42f), glow.copy(alpha = 0.06f))),
            fontFamily = ZelefinFont,
            fontWeight = FontWeight.Black,
            fontSize = (cardHeight.value * 0.72f).sp,
        ),
        softWrap = false,
        maxLines = 1,
        modifier = Modifier
            .align(Alignment.TopEnd)
            .wrapContentSize(Alignment.TopEnd, unbounded = true)
            .offset(x = cardWidth * 0.12f, y = -cardHeight * 0.22f)
            .clearAndSetSemantics {},
    )
}

/**
 * One genre's three colours and gradient style: a stable variant of the accent, like iOS
 * `ZelefinSurfaces.genrePalette(for:)`. [centerX]/[centerY] are fractions of the card for the radial glow.
 */
internal data class GenreCardColors(
    val base: Color,
    val mid: Color,
    val glow: Color,
    val linear: Boolean,
    val linearAngle: Float,
    val centerX: Float,
    val centerY: Float,
)

private val GenreHueOffsets = doubleArrayOf(-5.0, -4.0, -3.0, -1.0, 1.0, 3.0, 4.0, 5.0)
private val GenreRadialCenters = arrayOf(0.25f to 0.75f, 0.75f to 0.25f, 0.2f to 0.2f, 0.8f to 0.8f)

/** Seeded from the name (FNV-1a, same as iOS), so a genre looks the same every launch and on both apps. */
internal fun genreCardColors(accent: Color, name: String): GenreCardColors {
    var hash = 0xcbf29ce484222325uL
    for (byte in name.lowercase().encodeToByteArray()) {
        hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
    }
    val shift = Math.toRadians(GenreHueOffsets[(hash and 7uL).toInt()])
    val spread = Math.toRadians(3.0 + ((hash shr 3) and 3uL).toInt() * 1.0)

    val lab = DoubleArray(3).also { ColorUtils.colorToLAB(accent.toArgb(), it) }
    val angle = atan2(lab[2], lab[1])
    val accentChroma = hypot(lab[1], lab[2])
    fun tone(lightness: Double, chroma: Double, hue: Double) =
        Color(ColorUtils.LABToColor(lightness, chroma * cos(angle + hue), chroma * sin(angle + hue)))
    // Keep greys grey; otherwise push chroma so genre cards aren't washed out.
    val baseChroma = if (accentChroma < 8.0) accentChroma else min(42.0, max(accentChroma * 0.55, 28.0))
    val glowChroma = if (accentChroma < 8.0) accentChroma else min(92.0, max(accentChroma, 72.0))
    val midChroma = (baseChroma + glowChroma) / 2
    val kind = ((hash shr 5) and 3uL).toInt()
    val center = GenreRadialCenters[((hash shr 10) and 3uL).toInt()]
    return GenreCardColors(
        base = tone(8.0, baseChroma, shift),
        mid = tone(30.0 + ((hash shr 12) and 3uL).toInt() * 2.0, midChroma, shift + spread),
        glow = tone(59.0, glowChroma, shift - spread),
        linear = kind == 1 || kind == 3,
        linearAngle = ((hash shr 7) and 7uL).toInt() * 45f,
        centerX = center.first,
        centerY = center.second,
    )
}

/**
 * Dot grid under a three-colour gradient in the accent hue: linear or off-centre elliptical radial,
 * chosen per genre. The radial version is the original CSS
 * `radial-gradient(150% 80% at 25% 75%, glow/0.5 35%, base 100%)` over a `base` fill.
 */
@Composable
internal fun Modifier.accentBackdrop(name: String): Modifier {
    val accent = ZelefinCyan
    val colors = remember(accent, name) { genreCardColors(accent, name) }
    return drawBehind { drawAccentBackdrop(colors) }
}

@Composable
internal fun GenreCardBackdrop(name: String, modifier: Modifier = Modifier) {
    Box(modifier.accentBackdrop(name))
}

/** Strong enough that the accent glow reads on small genre cards; matches iOS. */
private const val GLOW_OPACITY = 0.78f

/**
 * Fine film grain: a small tile of black and white specks at low alpha, repeated over the gradient so it
 * reads as a subtle texture rather than a pattern. Generated once from a fixed seed, like iOS `GenreGrain`.
 */
private val GrainBrush: ShaderBrush by lazy {
    val side = 128
    val pixels = IntArray(side * side)
    var state = 0x9E3779B97F4A7C15uL
    for (i in pixels.indices) {
        state = state xor (state shl 13)
        state = state xor (state shr 7)
        state = state xor (state shl 17)
        val alpha = ((state and 0xFFuL).toInt() * 0.16f).toInt()
        val tone = if ((state shr 8) and 1uL == 0uL) 255 else 0
        pixels[i] = (alpha shl 24) or (tone shl 16) or (tone shl 8) or tone
    }
    val bitmap = android.graphics.Bitmap.createBitmap(pixels, side, side, android.graphics.Bitmap.Config.ARGB_8888)
    ShaderBrush(ImageShader(bitmap.asImageBitmap(), TileMode.Repeated, TileMode.Repeated))
}

private fun DrawScope.drawAccentBackdrop(colors: GenreCardColors) {
    drawRect(colors.base)
    if (colors.linear) {
        // Glow at the start of the direction, through the mid colour, down to the base.
        val radians = Math.toRadians(colors.linearAngle.toDouble())
        val dx = cos(radians).toFloat()
        val dy = sin(radians).toFloat()
        val half = (kotlin.math.abs(dx) * size.width + kotlin.math.abs(dy) * size.height) / 2f
        val center = Offset(size.width / 2f, size.height / 2f)
        drawRect(
            brush = Brush.linearGradient(
                0f to colors.glow.copy(alpha = GLOW_OPACITY),
                0.5f to colors.mid,
                1f to colors.base,
                start = Offset(center.x - dx * half, center.y - dy * half),
                end = Offset(center.x + dx * half, center.y + dy * half),
            ),
        )
        drawRect(GrainBrush)
        return
    }
    val radiusX = size.width * 1.5f
    val radiusY = size.height * 0.8f
    if (radiusX <= 0f || radiusY <= 0f) return
    // A radial brush is circular, so squash the canvas to make the 150% x 80% ellipse.
    val squash = radiusY / radiusX
    scale(scaleX = 1f, scaleY = squash, pivot = Offset.Zero) {
        drawRect(
            brush = Brush.radialGradient(
                0f to colors.glow.copy(alpha = GLOW_OPACITY),
                0.2f to colors.glow.copy(alpha = GLOW_OPACITY),
                0.6f to colors.mid,
                1f to colors.base,
                center = Offset(size.width * colors.centerX, size.height * colors.centerY / squash),
                radius = radiusX,
            ),
            size = Size(size.width, size.height / squash),
        )
    }
    drawRect(GrainBrush)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ArrangeSheet(
    rooms: List<LibraryRoom>,
    layout: LibraryLayout,
    onLayout: (LibraryLayout) -> Unit,
    onReset: () -> Unit,
    onDone: () -> Unit,
) {
    val statsToken = LibraryLayout.STATS_TOKEN
    val byId = remember(rooms) { rooms.associateBy { it.id } }
    // Room ids plus the Stats token, which sits first (above the cards) or last (below them).
    var order by remember(rooms.map { it.id }, layout.statsAbove) {
        mutableStateOf(if (layout.statsAbove) listOf(statsToken) + rooms.map { it.id } else rooms.map { it.id } + statsToken)
    }
    var dragging by remember { mutableStateOf<String?>(null) }
    var dragY by remember { mutableFloatStateOf(0f) }
    val stride = with(LocalDensity.current) { RoomStride.toPx() }
    fun target(from: Int): Int = (from + (dragY / stride).roundToInt()).coerceIn(0, max(order.size - 1, 0))

    Column(Modifier.fillMaxSize().then(if (PageBackdropPreferences.enabled) Modifier else Modifier.background(MaterialTheme.colorScheme.surface))) {
        TopAppBar(
            title = { Text(stringResource(R.string.library_arrange_title)) },
            windowInsets = WindowInsets(0, 0, 0, 0),
            actions = {
                TextButton(onClick = onDone) {
                    Text(stringResource(R.string.common_done), fontWeight = FontWeight.SemiBold)
                }
            },
            colors = TopAppBarDefaults.topAppBarColors(
                containerColor = if (PageBackdropPreferences.enabled) Color.Transparent else MaterialTheme.colorScheme.surface,
                titleContentColor = MaterialTheme.colorScheme.onSurface,
                actionIconContentColor = MaterialTheme.colorScheme.primary,
            ),
        )
        Column(
            Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 28.dp),
        ) {
            Text(
                stringResource(R.string.library_arrange_footer),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                fontSize = 15.sp,
            )
            Spacer(Modifier.height(28.dp))
            val from = order.indexOfFirst { it == dragging }
            order.forEachIndexed { index, rowId -> key(rowId) {
                val isStats = rowId == statsToken
                val rowName = if (isStats) "Stats" else byId[rowId]?.name.orEmpty()
                val shown = if (isStats) !layout.statsHidden else rowId !in layout.resolvedHidden(rooms)
                val isDragging = rowId == dragging
                val neighbor = when {
                    from < 0 || isDragging -> 0f
                    from < target(from) && index in (from + 1)..target(from) -> -stride
                    from > target(from) && index in target(from) until from -> stride
                    else -> 0f
                }
                val animated by animateFloatAsState(neighbor, tween(220), label = "roomShift")
                val dragModifier = Modifier.pointerInput(rowId) {
                    detectDragGestures(
                        onDragStart = {
                            dragging = rowId
                            dragY = 0f
                        },
                        onDrag = { change, amount ->
                            change.consume()
                            dragY += amount.y
                        },
                        onDragEnd = {
                            val start = order.indexOf(rowId)
                            if (start >= 0) {
                                val end = target(start)
                                if (end != start) {
                                    val next = order.toMutableList().apply { add(end, removeAt(start)) }
                                    // Stats only has two places: first, above the cards, or last, below them.
                                    val at = next.indexOf(statsToken)
                                    if (at != 0 && at != next.lastIndex) {
                                        next.removeAt(at)
                                        if (at * 2 < next.size) next.add(0, statsToken) else next.add(statsToken)
                                    }
                                    order = next
                                    onLayout(layout.copy(order = next.filter { it != statsToken }, statsAbove = next.first() == statsToken))
                                }
                            }
                            dragging = null
                            dragY = 0f
                        },
                        onDragCancel = {
                            dragging = null
                            dragY = 0f
                        },
                    )
                }
                Card(
                    modifier = Modifier
                        .padding(bottom = 10.dp)
                        .zIndex(if (isDragging) 1f else 0f)
                        .graphicsLayer {
                            translationY = if (isDragging) dragY else animated
                            val scale = if (isDragging) 1.03f else 1f
                            scaleX = scale
                            scaleY = scale
                        }
                        .fillMaxWidth()
                        .heightIn(min = 74.dp),
                    shape = ZelefinPosterShape,
                    colors = CardDefaults.cardColors(
                        containerColor = if (shown) {
                            MaterialTheme.colorScheme.surfaceContainerHigh
                        } else {
                            MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.55f)
                        },
                    ),
                    elevation = CardDefaults.cardElevation(defaultElevation = if (isDragging) 3.dp else 0.dp),
                ) {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 74.dp).padding(start = 6.dp, end = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                    Box(Modifier.size(44.dp).then(dragModifier), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.DragHandle, contentDescription = "Reorder $rowName", tint = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Column(Modifier.weight(1f).fillMaxHeight().then(dragModifier), verticalArrangement = Arrangement.Center) {
                        Text(rowName, color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.SemiBold, fontSize = 20.sp, maxLines = 1)
                        if (!shown) Text(stringResource(R.string.library_hidden), color = MaterialTheme.colorScheme.onSurfaceVariant, fontWeight = FontWeight.Medium, fontSize = 15.sp)
                    }
                    EyeButton(shown) {
                        if (isStats) {
                            onLayout(layout.copy(statsHidden = shown))
                        } else {
                            val hidden = layout.resolvedHidden(rooms).toMutableSet()
                            if (shown) hidden += rowId else hidden -= rowId
                            onLayout(layout.copy(hidden = hidden, usesDefaultHidden = false))
                        }
                    }
                    }
                }
            } }
            Spacer(Modifier.height(18.dp))
            Card(
                modifier = Modifier.padding(bottom = 10.dp).fillMaxWidth().heightIn(min = 64.dp),
                shape = ZelefinPosterShape,
                colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
                elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
            ) {
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(start = 16.dp, end = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Picture on Library Cards", color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, modifier = Modifier.weight(1f))
                    androidx.compose.material3.Switch(checked = layout.cardPicture, onCheckedChange = { onLayout(layout.copy(cardPicture = it)) })
                }
            }
            Spacer(Modifier.height(8.dp))
            Text(stringResource(R.string.library_also_on), color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.SemiBold, fontSize = 20.sp)
            Spacer(Modifier.height(12.dp))
            Text(stringResource(R.string.library_also_on_body), color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 15.sp)
            Spacer(Modifier.height(16.dp))
            LibraryPageBlock.entries.forEach { block ->
                val shown = block !in layout.hiddenBlocks
                Card(
                    modifier = Modifier.padding(bottom = 10.dp).fillMaxWidth().heightIn(min = 64.dp),
                    shape = ZelefinPosterShape,
                    colors = CardDefaults.cardColors(
                        containerColor = if (shown) {
                            MaterialTheme.colorScheme.surfaceContainerHigh
                        } else {
                            MaterialTheme.colorScheme.surfaceContainerHighest.copy(alpha = 0.55f)
                        },
                    ),
                    elevation = CardDefaults.cardElevation(defaultElevation = 0.dp),
                ) {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(start = 16.dp, end = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                    Icon(blockIcon(block), contentDescription = null, tint = MaterialTheme.colorScheme.onSurface, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(block.title, color = MaterialTheme.colorScheme.onSurface, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, modifier = Modifier.weight(1f))
                    EyeButton(shown) {
                        val hidden = if (shown) layout.hiddenBlocks + block else layout.hiddenBlocks - block
                        onLayout(layout.copy(hiddenBlocks = hidden))
                    }
                    }
                }
            }
            Spacer(Modifier.height(18.dp))
            TextButton(
                onClick = onReset,
                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
            ) {
                Text(stringResource(R.string.library_reset_arrangement), fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
            }
        }
    }
}

@Composable
private fun EyeButton(shown: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.size(44.dp)) {
        Icon(
            if (shown) Icons.Outlined.Visibility else Icons.Outlined.VisibilityOff,
            contentDescription = if (shown) "Hide" else "Show",
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

private fun columnCount(width: Dp): Int = max(3, ((width + 10.dp) / (124.dp + 10.dp)).toInt())

private fun washCandidates(item: MediaItem, session: SavedSession?): List<String> {
    val base = session?.serverUrl
    val backdrop = base?.let { ArtworkUrls.backdrop(it, item, session.accessToken, 960) }
    return (listOfNotNull(backdrop) + artworkCandidates(item, session, landscape = true)).distinct()
}

private fun kindIcon(kind: LibraryKind): ImageVector = when (kind) {
    LibraryKind.Movies -> Icons.Filled.Movie
    LibraryKind.Shows -> Icons.Filled.Tv
    LibraryKind.Music -> Icons.Filled.MusicNote
    LibraryKind.Photos -> Icons.Filled.Photo
    LibraryKind.LiveTV -> Icons.Filled.LiveTv
    LibraryKind.HomeVideos -> Icons.Filled.Videocam
    LibraryKind.Collections -> Icons.Filled.GridView
    LibraryKind.YouTube -> Icons.Filled.Subscriptions
    else -> Icons.Filled.VideoLibrary
}

private fun blockIcon(block: LibraryPageBlock): ImageVector = when (block) {
    LibraryPageBlock.Favorites -> Icons.Filled.Favorite
    LibraryPageBlock.Watchlist -> Icons.Filled.PlaylistAdd
    LibraryPageBlock.Genres -> Icons.Filled.GridView
    LibraryPageBlock.Collections -> Icons.Filled.ViewModule
}
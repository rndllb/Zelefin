package app.zelefin.client.ui

import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Search
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Refresh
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import app.zelefin.client.R
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.runtime.snapshotFlow
import app.zelefin.client.CatalogBrowseQuery
import app.zelefin.client.CatalogFeatureFilter
import app.zelefin.client.CatalogFilterChoice
import app.zelefin.client.CatalogFilterOptions
import app.zelefin.client.CatalogSortField
import app.zelefin.client.CatalogStatusFilter
import app.zelefin.client.CatalogVideoKind
import app.zelefin.client.orderedForCatalog
import app.zelefin.client.toggled
import app.zelefin.core.MediaItem
import app.zelefin.core.SavedSession
import kotlin.math.max

private val HeaderRowHeight = 59.dp
private val PillHeight = 45.dp
private val PillSegmentWidth = 46.dp
private val GridInset = 16.dp
private val GridColumnSpacing = 10.dp
private val GridRowSpacing = 20.dp

private enum class CatalogSheet { Sort, Filters }

private sealed interface FilterRoute {
    data object Root : FilterRoute
    data class Choices(val title: String) : FilterRoute
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CatalogBrowsePage(
    title: String,
    items: List<MediaItem>,
    query: CatalogBrowseQuery,
    options: CatalogFilterOptions,
    session: SavedSession?,
    refreshing: Boolean,
    loading: Boolean,
    bottomInset: Dp,
    onOpen: (MediaItem) -> Unit,
    onRefresh: () -> Unit,
    onQuery: (CatalogBrowseQuery) -> Unit,
    onLoadFilters: () -> Unit,
    onCoversDock: (Boolean) -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
    onBack: (() -> Unit)? = null,
    emptyMessage: String? = null,
) {
    var sheet by remember { mutableStateOf<CatalogSheet?>(null) }
    var draft by remember { mutableStateOf(query) }
    var filterRoute by remember { mutableStateOf<FilterRoute>(FilterRoute.Root) }
    val motion = rememberZelefinSheet(sheet)
    val shown = remember(items, query) { items.orderedForCatalog(query) }
    var headerVisible by remember { mutableStateOf(true) }
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val headerHeight = statusTop + HeaderRowHeight

    DisposableEffect(Unit) {
        onDispose { onCoversDock(false) }
    }
    LaunchedEffect(motion.displayed) { onCoversDock(motion.displayed != null) }
    LaunchedEffect(Unit) { onLoadFilters() }
    LaunchedEffect(query) {
        if (sheet == null) draft = query
    }
    LaunchedEffect(shown.isEmpty()) {
        if (shown.isEmpty()) headerVisible = true
    }
    BackHandler(enabled = motion.displayed != null) {
        if (sheet == CatalogSheet.Filters && filterRoute != FilterRoute.Root) {
            filterRoute = FilterRoute.Root
        } else {
            sheet = null
            onQuery(draft)
        }
    }

    Box(Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalGlassDiscsCovered provides (motion.displayed != null)) {
            Box(Modifier.fillMaxSize().zelefinSheetBackdrop(motion.progress)) {
                CatalogGrid(
                    title = title,
                    items = shown,
                    query = query,
                    session = session,
                    refreshing = refreshing,
                    loading = loading,
                    headerHeight = headerHeight,
                    bottomInset = bottomInset,
                    onOpen = onOpen,
                    onRefresh = onRefresh,
                    onHeaderVisible = { headerVisible = it },
                    emptyMessage = emptyMessage,
                )
                CatalogHeader(
                    title = title,
                    onBack = onBack,
                    visible = headerVisible,
                    pillShown = motion.displayed == null,
                    query = query,
                    session = session,
                    onSort = {
                        draft = query
                        sheet = CatalogSheet.Sort
                    },
                    onFilter = {
                        draft = query
                        filterRoute = FilterRoute.Root
                        sheet = CatalogSheet.Filters
                    },
                    onProfile = onProfile,
                    onSessions = onSessions,
                    onSettings = onSettings,
                    onSignOut = onSignOut,
                )
                if (motion.displayed != null) ZelefinSheetScrim(motion.progress)
            }
        }
        if (motion.displayed != null) {
            ZelefinSheetSurface(motion.progress) {
              CompositionLocalProvider(LocalZelefinInSheet provides true) {
                when (val page = motion.displayed) {
                    CatalogSheet.Sort -> SortSheet(
                        query = draft,
                        sorts = options.sorts,
                        onChange = { draft = it },
                        onDone = {
                            sheet = null
                            onQuery(draft)
                        },
                    )
                    CatalogSheet.Filters -> FilterSheet(
                        query = draft,
                        options = options,
                        route = filterRoute,
                        onRoute = { filterRoute = it },
                        onChange = { draft = it },
                        onDone = {
                            sheet = null
                            onQuery(draft)
                        },
                    )
                    null -> Unit
                }
              }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CatalogGrid(
    title: String,
    items: List<MediaItem>,
    query: CatalogBrowseQuery,
    session: SavedSession?,
    refreshing: Boolean,
    loading: Boolean,
    headerHeight: Dp,
    bottomInset: Dp,
    onOpen: (MediaItem) -> Unit,
    onRefresh: () -> Unit,
    onHeaderVisible: (Boolean) -> Unit,
    emptyMessage: String?,
) {
    val refreshState = rememberPullToRefreshState()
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
        when {
            items.isEmpty() && loading -> {
                Box(Modifier.fillMaxSize().padding(top = headerHeight), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = ZelefinCyan)
                }
            }
            items.isEmpty() -> {
                Column(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .padding(top = headerHeight + 40.dp, start = 32.dp, end = 32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        if (query.isDefault) {
                            stringResource(R.string.library_no_titles)
                        } else {
                            stringResource(R.string.library_no_matches)
                        },
                        color = Color.White,
                        fontFamily = ZelefinFont,
                        fontWeight = FontWeight.Bold,
                        fontSize = 22.sp,
                    )
                    Spacer(Modifier.height(8.dp))
                    Text(
                        if (query.isDefault) {
                            emptyMessage ?: stringResource(R.string.library_no_titles_body)
                        } else {
                            stringResource(R.string.library_no_matches_body)
                        },
                        color = ZelefinMuted,
                        fontSize = 16.sp,
                    )
                }
            }
            else -> {
                BoxWithConstraints(Modifier.fillMaxSize()) {
                    val inner = maxWidth - GridInset * 2
                    val count = max(3, ((inner + GridColumnSpacing) / (124.dp + GridColumnSpacing)).toInt())
                    val gridState = rememberLazyGridState()
                    var previousOffset by remember { mutableIntStateOf(0) }
                    var showingHeader by remember { mutableStateOf(true) }
                    LaunchedEffect(gridState) {
                        snapshotFlow {
                            gridState.firstVisibleItemIndex * 100_000 + gridState.firstVisibleItemScrollOffset
                        }.collect { offset ->
                            val delta = offset - previousOffset
                            previousOffset = offset
                            showingHeader = when {
                                offset <= 40 -> true
                                delta > 12 -> false
                                delta < -12 -> true
                                else -> showingHeader
                            }
                            onHeaderVisible(showingHeader)
                        }
                    }
                    Box(Modifier.fillMaxSize()) {
                        LazyVerticalGrid(
                            state = gridState,
                            columns = GridCells.Fixed(count),
                            contentPadding = PaddingValues(start = GridInset, end = GridInset, top = headerHeight, bottom = bottomInset),
                            horizontalArrangement = Arrangement.spacedBy(GridColumnSpacing),
                            verticalArrangement = Arrangement.spacedBy(GridRowSpacing),
                            modifier = Modifier.fillMaxSize(),
                        ) {
                            items(items, key = { it.id }) { item ->
                                CatalogPoster(item, session) { onOpen(item) }
                            }
                        }
                        CatalogAlphabetRail(
                            items = items,
                            gridState = gridState,
                            modifier = Modifier.align(Alignment.CenterEnd).padding(top = headerHeight),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CatalogPoster(item: MediaItem, session: SavedSession?, onClick: () -> Unit) {
    Box(
        Modifier
            .fillMaxWidth()
            .aspectRatio(2f / 3f)
            .clickable(onClick = onClick)
            .posterChrome(),
    ) {
        if (item.usesGeneratedCollage()) {
            CollectionArtwork(item, session, item.name, Modifier.fillMaxSize())
        } else {
            CachedArtwork(
                urls = artworkCandidates(item, session, landscape = false),
                contentDescription = item.name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize().background(Color.White.copy(alpha = 0.08f)),
            )
        }
        ItemPosterMarks(item, portrait = true)
    }
}

@Composable
private fun CatalogHeader(
    title: String,
    onBack: (() -> Unit)?,
    visible: Boolean,
    pillShown: Boolean,
    query: CatalogBrowseQuery,
    session: SavedSession?,
    onSort: () -> Unit,
    onFilter: () -> Unit,
    onProfile: () -> Unit,
    onSessions: () -> Unit,
    onSettings: () -> Unit,
    onSignOut: () -> Unit,
) {
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(180), label = "header")
    val shift by animateDpAsState(if (visible) 0.dp else (-120).dp, tween(180), label = "headerShift")
    Row(
        Modifier
            .fillMaxWidth()
            .offset(y = shift)
            .graphicsLayer { this.alpha = alpha }
            .statusBarsPadding()
            .padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null) {
            GlassBackDisc("catalog-back-$title", visible, onBack)
            Spacer(Modifier.width(12.dp))
        }
        Text(
            title,
            color = Color.White,
            fontFamily = ZelefinFont,
            fontWeight = if (onBack != null) FontWeight.SemiBold else FontWeight.Bold,
            fontSize = if (onBack != null) 22.sp else 34.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .weight(1f)
                .clearOfTabletTopBar()
                .then(if (onBack == null) Modifier.tabTitleBesideSidebar() else Modifier),
        )
        CatalogSortFilterPill("catalog-sort-filter-$title", query.activeFilterCount, visible && pillShown, onSort, onFilter)
        if (onBack == null) {
            Spacer(Modifier.width(12.dp))
            AccountAvatarMenu(session, onProfile, onSessions, onSettings, onSignOut)
        }
    }
}

@Composable
fun GlassBackDisc(key: String, shown: Boolean, onBack: () -> Unit) {
    Box(
        Modifier
            .size(PillHeight)
            .then(
                if (shown) {
                    Modifier.zelefinGlassDisc(key, "Back", Icons.AutoMirrored.Outlined.ArrowBack, onBack)
                } else {
                    Modifier
                },
            ),
    )
}

@Composable
private fun CatalogSortFilterPill(key: String, filterCount: Int, shown: Boolean, onSort: () -> Unit, onFilter: () -> Unit) {
    Box(
        Modifier
            .size(width = PillSegmentWidth * 2 + 1.dp, height = PillHeight)
            .then(
                if (shown) {
                    Modifier.zelefinGlassSplit(
                        key = key,
                        leadingDescription = "Sort",
                        leadingIcon = Icons.Filled.SwapVert,
                        trailingDescription = "Filters",
                        trailingIcon = Icons.Filled.FilterList,
                        onLeading = onSort,
                        onTrailing = onFilter,
                        badge = filterCount,
                    )
                } else {
                    Modifier
                },
            ),
    )
}

@Composable
private fun SortSheet(
    query: CatalogBrowseQuery,
    sorts: List<CatalogSortField>,
    onChange: (CatalogBrowseQuery) -> Unit,
    onDone: () -> Unit,
) {
    // The iOS sheet is the Settings page: glass X top left, centered title, inset grouped rows.
    SettingsPage(title = "Sort", onBack = onDone, bar = SettingsBarAction.Done) {
        SettingsSectionLabel("Sort By")
        SettingsGroup {
            sorts.forEachIndexed { index, field ->
                if (index > 0) CheckDivider()
                CheckRow(field.title, selected = query.sort == field) {
                    onChange(query.copy(sort = field, sortAscending = if (field.allowsDirection) query.sortAscending else true))
                }
            }
        }
        if (query.sort.allowsDirection) {
            SettingsSectionLabel("Order")
            SettingsGroup {
                CheckRow("Ascending", selected = query.sortAscending) { onChange(query.copy(sortAscending = true)) }
                CheckDivider()
                CheckRow("Descending", selected = !query.sortAscending) { onChange(query.copy(sortAscending = false)) }
            }
        }
    }
}

@Composable
private fun FilterSheet(
    query: CatalogBrowseQuery,
    options: CatalogFilterOptions,
    route: FilterRoute,
    onRoute: (FilterRoute) -> Unit,
    onChange: (CatalogBrowseQuery) -> Unit,
    onDone: () -> Unit,
) {
    val motion = rememberZelefinPush(route) { from, to ->
        when {
            from == FilterRoute.Root && to is FilterRoute.Choices -> ZelefinPushRelation.Push
            from is FilterRoute.Choices && to == FilterRoute.Root -> ZelefinPushRelation.Pop
            else -> ZelefinPushRelation.None
        }
    }
    ZelefinPush(motion) { page ->
        when (page) {
            FilterRoute.Root -> FilterRoot(query, options, onChange, onRoute, onDone)
            is FilterRoute.Choices -> FilterChoices(page.title, query, options, onChange) { onRoute(FilterRoute.Root) }
        }
    }
}

/** The bar's "Clear" capsule; dimmed while there is nothing to clear, like a disabled iOS button. */
@Composable
private fun ClearButton(enabled: Boolean, onClick: () -> Unit) {
    Box(Modifier.graphicsLayer { alpha = if (enabled) 1f else 0.4f }) {
        SettingsGlassButton("Clear", { if (enabled) onClick() }, circle = false) {
            Text("Clear", color = Color.White, fontFamily = ZelefinFont, fontSize = 17.sp)
        }
    }
}

@Composable
private fun <T> CheckSection(title: String, values: List<T>, isSelected: (T) -> Boolean, label: (T) -> String, onToggle: (T) -> Unit) {
    SettingsSectionLabel(title)
    SettingsGroup {
        values.forEachIndexed { index, value ->
            if (index > 0) CheckDivider()
            CheckRow(label(value), selected = isSelected(value)) { onToggle(value) }
        }
    }
}

@Composable
private fun FilterRoot(
    query: CatalogBrowseQuery,
    options: CatalogFilterOptions,
    onChange: (CatalogBrowseQuery) -> Unit,
    onRoute: (FilterRoute) -> Unit,
    onDone: () -> Unit,
) {
    SettingsPage(
        title = "Filters",
        onBack = onDone,
        bar = SettingsBarAction.Done,
        trailing = { ClearButton(query.activeFilterCount > 0) { onChange(query.cleared()) } },
    ) {
        CheckSection("Filters", CatalogStatusFilter.entries, { it in query.statuses }, { it.title }) {
            onChange(query.copy(statuses = query.statuses.toggled(it)))
        }
        if (options.fileFilters) {
            CheckSection("Features", CatalogFeatureFilter.entries, { it in query.features }, { it.title }) {
                onChange(query.copy(features = query.features.toggled(it)))
            }
            CheckSection("Video Type", CatalogVideoKind.entries, { it in query.videoKinds }, { it.title }) {
                onChange(query.copy(videoKinds = query.videoKinds.toggled(it)))
            }
        }
        ChoiceLinks(query, options, onRoute)
    }
}

@Composable
private fun ChoiceLinks(query: CatalogBrowseQuery, options: CatalogFilterOptions, onRoute: (FilterRoute) -> Unit) {
    val rows = buildList {
        if (options.genres.isNotEmpty()) add("Genres" to summary(query.genres, options.genres))
        if (options.officialRatings.isNotEmpty()) add("Parental Ratings" to summary(query.officialRatings, options.officialRatings))
        if (options.tags.isNotEmpty()) add("Tags" to summary(query.tags, options.tags))
        if (options.years.isNotEmpty()) add("Years" to yearSummary(query))
        if (options.studios.isNotEmpty()) add("Studios" to summary(query.studios, options.studios))
        if (options.languages.isNotEmpty()) {
            add("Audio Languages" to summary(query.audioLanguages, options.languages))
            add("Subtitle Languages" to summary(query.subtitleLanguages, options.languages))
        }
    }
    rows.forEach { (title, value) ->
        Spacer(Modifier.height(20.dp))
        SettingsGroup {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { onRoute(FilterRoute.Choices(title)) }
                    .padding(horizontal = SettingsContentInset, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(title, color = Color.White, fontFamily = ZelefinFont, fontSize = 17.sp, modifier = Modifier.weight(1f))
                Text(value, color = IOSColors.secondaryLabel, fontFamily = ZelefinFont, fontSize = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 180.dp))
                Spacer(Modifier.width(6.dp))
                Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, contentDescription = null, tint = IOSColors.tertiaryLabel, modifier = Modifier.size(20.dp))
            }
        }
    }
}

@Composable
private fun FilterChoices(
    title: String,
    query: CatalogBrowseQuery,
    options: CatalogFilterOptions,
    onChange: (CatalogBrowseQuery) -> Unit,
    onBack: () -> Unit,
) {
    var search by remember { mutableStateOf("") }
    val choices = when (title) {
        "Genres" -> options.genres
        "Parental Ratings" -> options.officialRatings
        "Tags" -> options.tags
        "Years" -> options.years
        "Studios" -> options.studios
        else -> options.languages
    }
    val selected = when (title) {
        "Genres" -> query.genres
        "Parental Ratings" -> query.officialRatings
        "Tags" -> query.tags
        "Years" -> query.years.map { it.toString() }.toSet()
        "Studios" -> query.studios
        "Audio Languages" -> query.audioLanguages
        else -> query.subtitleLanguages
    }
    val visible = choices.filter { search.isBlank() || it.name.contains(search, ignoreCase = true) }
    SettingsPage(
        title = title,
        onBack = onBack,
        bar = SettingsBarAction.Back,
        trailing = { ClearButton(selected.isNotEmpty()) { onChange(query.withSelection(title, emptySet())) } },
    ) {
        // iOS's always-visible search drawer: a rounded field with a magnifier.
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = SettingsGroupMargin)
                .clip(RoundedCornerShape(50))
                .background(Color.White.copy(alpha = 0.10f))
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Outlined.Search, contentDescription = null, tint = IOSColors.secondaryLabel, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
            BasicTextField(
                value = search,
                onValueChange = { search = it },
                singleLine = true,
                textStyle = TextStyle(color = Color.White, fontSize = 17.sp, fontFamily = ZelefinFont),
                cursorBrush = SolidColor(ZelefinCyan),
                modifier = Modifier.weight(1f),
                decorationBox = { inner ->
                    if (search.isEmpty()) Text(stringResource(R.string.common_search), color = IOSColors.secondaryLabel, fontFamily = ZelefinFont, fontSize = 17.sp)
                    inner()
                },
            )
        }
        Spacer(Modifier.height(20.dp))
        // Long lists (studios, tags) are cut at 500 rows so the page opens at once; searching finds the rest.
        val shown = visible.take(500)
        SettingsGroup {
            shown.forEachIndexed { index, choice ->
                if (index > 0) CheckDivider()
                CheckRow(choice.name, selected = choice.id in selected) {
                    onChange(query.withSelection(title, selected.toggled(choice.id)))
                }
            }
        }
    }
}

private fun CatalogBrowseQuery.withSelection(title: String, selected: Set<String>): CatalogBrowseQuery = when (title) {
    "Genres" -> copy(genres = selected)
    "Parental Ratings" -> copy(officialRatings = selected)
    "Tags" -> copy(tags = selected)
    "Years" -> copy(years = selected.mapNotNull { it.toIntOrNull() }.toSet())
    "Studios" -> copy(studios = selected)
    "Audio Languages" -> copy(audioLanguages = selected)
    else -> copy(subtitleLanguages = selected)
}

private fun summary(selected: Set<String>, choices: List<CatalogFilterChoice>): String {
    if (selected.isEmpty()) return "Any"
    val names = choices.filter { it.id in selected }.map { it.name }
    if (names.size <= 2) return names.joinToString(", ")
    return "${names.size} selected"
}

private fun yearSummary(query: CatalogBrowseQuery): String {
    if (query.years.isEmpty()) return "Any"
    val years = query.years.sortedDescending().map { it.toString() }
    if (years.size <= 2) return years.joinToString(", ")
    return "${years.size} selected"
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SheetBar(
    title: String,
    leading: String? = null,
    leadingEnabled: Boolean = true,
    trailing: String = "Done",
    trailingEnabled: Boolean = true,
    onLeading: (() -> Unit)? = null,
    onTrailing: (() -> Unit)? = null,
    onDone: (() -> Unit)? = null,
) {
    val leadingIcon = when (leading) {
        "Cancel", "Close" -> Icons.Outlined.Close
        "Back" -> Icons.AutoMirrored.Outlined.ArrowBack
        else -> null
    }
    val action = onTrailing ?: onDone
    val label = if (onTrailing != null) trailing else "Done"
    val enabled = if (onTrailing != null) trailingEnabled else true
    TopAppBar(
        title = { Text(title, style = MaterialTheme.typography.titleLarge, maxLines = 1) },
        navigationIcon = {
            when {
                leading == null -> Unit
                leadingIcon != null -> IconButton(onClick = { onLeading?.invoke() }, enabled = leadingEnabled) {
                    Icon(leadingIcon, contentDescription = leading)
                }
                else -> TextButton(onClick = { onLeading?.invoke() }, enabled = leadingEnabled) { Text(leading) }
            }
        },
        actions = {
            if (action != null) {
                if (label == "Refresh") {
                    IconButton(onClick = action, enabled = enabled) { Icon(Icons.Outlined.Refresh, contentDescription = label) }
                } else {
                    TextButton(onClick = action, enabled = enabled) { Text(label) }
                }
            }
        },
        windowInsets = WindowInsets(0, 0, 0, 0),
        colors = TopAppBarDefaults.topAppBarColors(
            containerColor = Color.Transparent,
            titleContentColor = MaterialTheme.colorScheme.onSurface,
            navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
            actionIconContentColor = MaterialTheme.colorScheme.onSurface,
        ),
    )
}

@Composable
internal fun SectionLabel(text: String) {
    SettingsSectionLabel(text)
}

@Composable
private fun CheckDivider() {
    Box(Modifier.fillMaxWidth().padding(start = SettingsContentInset).height(0.5.dp).background(IOSColors.separator))
}

@Composable
private fun CheckRow(title: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = SettingsContentInset, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, color = Color.White, fontFamily = ZelefinFont, fontSize = 17.sp, modifier = Modifier.weight(1f))
        if (selected) {
            Icon(Icons.Filled.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(22.dp))
        }
    }
}

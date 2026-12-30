package app.zelefin.client.ui

import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.TheaterComedy
import androidx.compose.material.icons.filled.ArrowOutward
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.draw.rotate
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.compose.runtime.produceState
import app.zelefin.client.evey.isServerAdmin
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.WatchBar
import app.zelefin.client.WatchFormat
import app.zelefin.client.WatchLibraryProgress
import app.zelefin.client.WatchLibraryTotals
import app.zelefin.client.WatchPeriod
import app.zelefin.client.WatchRanked
import app.zelefin.client.WatchRecord
import app.zelefin.client.WatchStatsEngine
import app.zelefin.client.WatchStatsSummary

/** Library > Stats: watch time, activity, habits, rankings, taste and library progress. */
/** The loaded history, or null when the load failed (so a hiccup is never shown as "no history yet"). */
private suspend fun loadOrNull(load: suspend () -> Pair<List<WatchRecord>, WatchLibraryTotals>): Pair<List<WatchRecord>, WatchLibraryTotals>? =
    try {
        load()
    } catch (e: kotlin.coroutines.cancellation.CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
internal fun StatsPage(
    bottomInset: Dp,
    onBack: () -> Unit,
    load: suspend ((Pair<List<WatchRecord>, WatchLibraryTotals>) -> Unit) -> Pair<List<WatchRecord>, WatchLibraryTotals>,
) {
    var data by remember { mutableStateOf<Pair<List<WatchRecord>, WatchLibraryTotals>?>(null) }
    var period by remember { mutableStateOf(WatchPeriod.Week) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    // Evey's administrators can switch to the whole server's figures.
    val model: app.zelefin.client.ZelefinModel = viewModel()
    var server by remember { mutableStateOf(false) }
    val isServerAdmin by produceState(false) { value = model.eveyOrNull()?.isServerAdmin() == true }
    LaunchedEffect(attempt) {
        failed = false
        data = loadOrNull { load { partial -> data = partial } } ?: data
        failed = data == null
    }

    Column(Modifier.fillMaxSize().then(if (PageBackdropPreferences.enabled) Modifier else Modifier.background(MaterialTheme.colorScheme.surface))) {
        TopAppBar(
            title = { Text("Stats", Modifier.pageTitle()) },
            navigationIcon = {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Outlined.ArrowBack, contentDescription = "Back") }
            },
            colors = TopAppBarDefaults.topAppBarColors(
                containerColor = if (PageBackdropPreferences.enabled) Color.Transparent else MaterialTheme.colorScheme.surface,
                titleContentColor = MaterialTheme.colorScheme.onSurface,
                navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
            ),
        )
        val loaded = data
        if (isServerAdmin) {
            Box(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) { ScopePicker(server) { server = it } }
        }
        when {
            server -> Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = bottomInset + 24.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) { EveyServerStatsSection(model) }
            model.eveyOrNull() != null -> Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = bottomInset + 24.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) { EveyMyStatsSection(model) }
            failed -> Box(Modifier.fillMaxSize().padding(32.dp).clickable { attempt++ }, contentAlignment = Alignment.Center) {
                Text("Couldn't load your stats. Tap to try again.", color = ZelefinMuted, fontSize = 16.sp)
            }
            loaded == null -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { SkeletonList() }
            loaded.first.isEmpty() -> Box(Modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
                Text("No watch history yet. Watch something and your stats will show up here.", color = ZelefinMuted, fontSize = 16.sp)
            }
            else -> {
                val summary = remember(loaded, period) { WatchStatsEngine.summary(loaded.first, loaded.second, period) }
                Column(
                    Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = bottomInset + 24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    PeriodPicker(period) { period = it }
                    StatsContent(summary)
                }
            }
        }
    }
}

@Composable
private fun ScopePicker(server: Boolean, onSelect: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color.White.copy(alpha = 0.08f)).padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        listOf(false to "My Stats", true to "Server").forEach { (value, title) ->
            val on = value == server
            Box(
                Modifier.weight(1f).clip(RoundedCornerShape(10.dp))
                    .background(if (on) ZelefinCyan else Color.Transparent)
                    .clickable { onSelect(value) }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(title, color = if (on) Color.Black else Color.White, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            }
        }
    }
}

@Composable
private fun PeriodPicker(selected: WatchPeriod, onSelect: (WatchPeriod) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Color.White.copy(alpha = 0.08f)).padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        WatchPeriod.entries.forEach { option ->
            val on = option == selected
            Box(
                Modifier.weight(1f).clip(RoundedCornerShape(10.dp))
                    .background(if (on) ZelefinCyan else Color.Transparent)
                    .clickable { onSelect(option) }
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(option.title, color = if (on) Color.Black else Color.White, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, maxLines = 1)
            }
        }
    }
}

/** The Library page's Stats section: recent hours and counts, the top show and genre, and an Overview link. */
@Composable
internal fun LibraryStatsSection(load: suspend ((Pair<List<WatchRecord>, WatchLibraryTotals>) -> Unit) -> Pair<List<WatchRecord>, WatchLibraryTotals>, onOverview: () -> Unit) {
    var data by remember { mutableStateOf<Pair<List<WatchRecord>, WatchLibraryTotals>?>(null) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    val model: app.zelefin.client.ZelefinModel = viewModel()
    val evey = model.eveyOrNull() != null
    LaunchedEffect(attempt) {
        if (evey) return@LaunchedEffect
        failed = false
        data = loadOrNull { load { partial -> data = partial } } ?: data
        failed = data == null
    }
    val loaded = data
    // This week, or the last month when the week is still empty, so the section is rarely blank.
    val summary = remember(loaded) {
        loaded?.takeIf { it.first.isNotEmpty() }?.let {
            WatchStatsEngine.summary(it.first, it.second, WatchPeriod.Week).takeUnless { s -> s.isEmpty }
                ?: WatchStatsEngine.summary(it.first, it.second, WatchPeriod.Month)
        }
    }
    BoxWithConstraints(Modifier.padding(horizontal = 16.dp).padding(bottom = 20.dp)) {
        val width = maxWidth
        val wide = width >= WideStatsWidth
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Stats", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 20.sp, modifier = Modifier.weight(1f))
                Text(
                    "Overview ›", color = ZelefinCyan, fontWeight = FontWeight.SemiBold, fontSize = 14.sp,
                    modifier = Modifier.clip(RoundedCornerShape(50)).clickable(onClick = onOverview).padding(horizontal = 8.dp, vertical = 6.dp),
                )
            }
            if (evey) {
                EveyStatsPreview(model, width, onOverview)
            } else if (failed) {
                Box(Modifier.fillMaxWidth().clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).clickable { attempt++ }.padding(18.dp), contentAlignment = Alignment.CenterStart) {
                    Text("Couldn't load your stats. Tap to try again.", color = ZelefinMuted, fontSize = 13.sp)
                }
            } else if (loaded == null) {
                // Same layout as the real section, with the numbers ticking until the history arrives.
                CountsLoading {
                    val empty = WatchStatsEngine.summary(emptyList(), WatchLibraryTotals(), WatchPeriod.Week)
                    if (wide) StatsDashboard(empty, width, loading = true) else Hero(empty)
                }
            } else if (summary == null) {
                Box(Modifier.fillMaxWidth().clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(18.dp), contentAlignment = Alignment.CenterStart) {
                    Text("Watch something and your stats will show up here.", color = ZelefinMuted, fontSize = 13.sp)
                }
            } else if (wide) {
                Box(Modifier.clip(StatsCardShape).clickable(onClick = onOverview)) { StatsDashboard(summary, width) }
            } else Column(Modifier.clickable(onClick = onOverview), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Hero(summary)
                val topShow = summary.topShows.firstOrNull()
                val topGenre = summary.topGenres.firstOrNull()
                if (topShow != null || topGenre != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        topShow?.let { FavouriteTile("Top show", it.name, Icons.Filled.Tv, Modifier.weight(1f)) }
                        topGenre?.let { FavouriteTile("Top genre", it.name, Icons.Filled.TheaterComedy, Modifier.weight(1f)) }
                    }
                }
            }
        }
    }
}

@Composable
internal fun FavouriteTile(label: String, value: String, icon: ImageVector, modifier: Modifier) {
    Row(
        modifier.clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        StatIcon(icon)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(label, color = ZelefinMuted, fontSize = 12.sp, maxLines = 1)
            // A long name shrinks a little before it is cut short, as on iOS.
            var size by remember(value) { mutableStateOf(16f) }
            Text(
                value, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = size.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                onTextLayout = { if (it.isLineEllipsized(0) && size > 12.8f) size -= 0.8f },
            )
        }
    }
}

/** An accent icon on a soft accent disc, as iOS marks its stat tiles. */
@Composable
internal fun StatIcon(icon: ImageVector) {
    Box(Modifier.size(34.dp).clip(RoundedCornerShape(50)).background(ZelefinCyan.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = null, tint = ZelefinCyan, modifier = Modifier.size(18.dp))
    }
}

internal val StatsCardShape = RoundedCornerShape(26.dp)

@Composable
private fun StatsContent(s: WatchStatsSummary) {
    Hero(s)
    if (s.isEmpty) {
        StatsCard("Nothing in this period") { Text("Try a longer period to see more.", color = ZelefinMuted, fontSize = 14.sp) }
    } else {
        StatsCard("Activity", trailing = s.period.title) { SmoothChart(s.chart, 150.dp, thin = s.chart.size > 12) }
        StatsCard("Habits") {
            Caption("By day of the week")
            PillColumns(s.habits.weekdays, 110.dp)
            Caption("Time of day")
            val total = s.habits.dayParts.sumOf { it.seconds }.coerceAtLeast(1.0)
            s.habits.dayParts.forEach { part -> MeterRow(part.label, part.seconds / total, WatchFormat.percent(part.seconds / total)) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                FactTile(WatchFormat.duration(s.habits.averageSecondsPerActiveDay), "per active day", Modifier.weight(1f))
                FactTile(s.habits.activeDays.toString(), "active days", Modifier.weight(1f))
                FactTile(s.habits.longestStreak.toString(), "day streak", Modifier.weight(1f))
            }
        }
        RankedCard("Top Shows", s.topShows) { "${WatchFormat.duration(it.seconds)} · ${it.count} ep" }
        RankedCard("Top Movies", s.topMovies) { WatchFormat.duration(it.seconds) }
        RankedCard("Top Genres", s.topGenres) { "${WatchFormat.duration(it.seconds)} · ${it.count} titles" }
        RankedCard("Most Watched Actors", s.topActors) { "${WatchFormat.duration(it.seconds)} · ${it.count} titles" }
        RankedCard("Most Watched Directors", s.topDirectors) { "${WatchFormat.duration(it.seconds)} · ${it.count} titles" }
        if (s.taste.summary != null || s.taste.decades.isNotEmpty()) {
            StatsCard("Your Taste") {
                s.taste.summary?.let { Text(it, color = Color.White, fontSize = 15.sp) }
                if (s.taste.decades.isNotEmpty()) {
                    Caption("Decades")
                    PillColumns(s.taste.decades.reversed().map { WatchBar(it.name, it.seconds) }, 90.dp)
                }
            }
        }
        if (s.highlights.isNotEmpty()) {
            StatsCard("Highlights") {
                s.highlights.chunked(2).forEach { pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        pair.forEach { h ->
                            Column(
                                Modifier.weight(1f).clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.06f)).padding(12.dp),
                                verticalArrangement = Arrangement.spacedBy(3.dp),
                            ) {
                                StatIcon(highlightIcon(h.title))
                                Spacer(Modifier.height(4.dp))
                                Caption(h.title)
                                Text(h.detail, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, maxLines = 2)
                            }
                        }
                        if (pair.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
            }
        }
    }
    RankedCard("On Repeat", s.onRepeat) { "${it.count}×" }
    LibraryProgressCards(s.library)
    Text(
        "A title counts in the period of its last play. Rewatches add up in All Time.",
        color = Color.White.copy(alpha = 0.45f),
        fontSize = 11.sp,
    )
}

internal fun highlightIcon(title: String): ImageVector = when (title) {
    "Busiest day" -> Icons.Filled.LocalFireDepartment
    "Biggest binge" -> Icons.Filled.Tv
    "Longest streak" -> Icons.Filled.EventAvailable
    "Longest movie" -> Icons.Filled.Movie
    "Favourite day" -> Icons.Filled.WbSunny
    else -> Icons.Filled.Bedtime
}

/** Solid accent tile with the headline number and level bars, then three count tiles. */
@Composable
private fun Hero(s: WatchStatsSummary) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        HeroTile(s, Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            CountTile(s.episodes.toDouble(), "Episodes", Icons.Filled.SmartDisplay, Modifier.weight(1f))
            CountTile(s.shows.toDouble(), "Shows", Icons.Filled.Tv, Modifier.weight(1f))
            CountTile(s.movies.toDouble(), "Movies", Icons.Filled.Movie, Modifier.weight(1f))
        }
    }
}

/** The accent tile. `tall` keeps the figures at the bottom of a taller tile and draws bigger bars. */
@Composable
internal fun HeroTile(s: WatchStatsSummary, modifier: Modifier, tall: Boolean = false) {
    Column(
        modifier.clip(StatsCardShape)
            .background(Brush.linearGradient(listOf(ZelefinCyan, ZelefinCyan.copy(alpha = 0.75f))))
            .padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(s.period.sentence, color = Color.White.copy(alpha = 0.85f), fontSize = 14.sp, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f))
            s.changeVersusPrevious?.let { change ->
                Row(
                    Modifier.clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.2f)).padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    // Up and to the right, turned a quarter for down and to the right.
                    Icon(Icons.Filled.ArrowOutward, contentDescription = if (change >= 0) "Up" else "Down", tint = Color.White, modifier = Modifier.size(13.dp).rotate(if (change >= 0) 0f else 90f))
                    Text(WatchFormat.percent(kotlin.math.abs(change)), color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                }
            }
        }
        if (tall) Spacer(Modifier.weight(1f))
        Row(verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    CountUp(s.seconds, { WatchFormat.hours(it) }, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 46.sp, tickMax = 3_600_000.0)
                    Text("Hrs", color = Color.White.copy(alpha = 0.8f), fontSize = 14.sp, modifier = Modifier.padding(bottom = 9.dp))
                }
                Text("hours watched", color = Color.White.copy(alpha = 0.75f), fontSize = 12.sp)
            }
            MiniBars(s.chart.takeLast(14), tall)
        }
    }
}

@Composable
private fun MiniBars(bars: List<WatchBar>, tall: Boolean = false) {
    val height = if (tall) 110.dp else 60.dp
    val peak = bars.maxOfOrNull { it.seconds }?.coerceAtLeast(1.0) ?: 1.0
    Row(Modifier.height(height), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.Bottom) {
        bars.forEach { bar ->
            Box(
                Modifier.width(if (tall) 12.dp else 6.dp).height((height * (bar.seconds / peak).toFloat()).coerceAtLeast(7.dp))
                    .clip(RoundedCornerShape(50))
                    .background(Color.White.copy(alpha = if (bar.seconds > 0) 0.95f else 0.3f)),
            )
        }
    }
}

@Composable
internal fun CountTile(
    value: Double,
    label: String,
    icon: ImageVector,
    modifier: Modifier,
    tickMax: Double = 99_999.0,
    fontSize: androidx.compose.ui.unit.TextUnit = 24.sp,
    format: (Double) -> String = { java.text.NumberFormat.getIntegerInstance().format(Math.round(it)) },
) {
    Column(modifier.clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(14.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        StatIcon(icon)
        Spacer(Modifier.height(6.dp))
        CountUp(value, format, color = Color.White, fontWeight = FontWeight.Bold, fontSize = fontSize, tickMax = tickMax)
        Text(label, color = ZelefinMuted, fontSize = 12.sp, maxLines = 1)
    }
}

private val CountsLoadingLocal = androidx.compose.runtime.compositionLocalOf { false }

/** Numbers inside tick through random values instead of showing a spinner while their totals load. */
@Composable
private fun CountsLoading(content: @Composable () -> Unit) {
    androidx.compose.runtime.CompositionLocalProvider(CountsLoadingLocal provides true, content = content)
}

/** A number that rolls up from zero to its total when it appears, and again whenever the total changes. */
@Composable
private fun CountUp(
    target: Double,
    format: (Double) -> String,
    color: Color,
    fontWeight: FontWeight,
    fontSize: androidx.compose.ui.unit.TextUnit,
    tickMax: Double = 99_999.0,
) {
    val loading = CountsLoadingLocal.current
    val shown = remember { androidx.compose.animation.core.Animatable(0f) }
    var tick by remember { mutableStateOf(0.0) }
    LaunchedEffect(loading) {
        while (loading) {
            tick = kotlin.random.Random.nextDouble(tickMax / 1000.0, tickMax)
            kotlinx.coroutines.delay(70)
        }
    }
    LaunchedEffect(target, loading) {
        if (!loading) shown.animateTo(target.toFloat(), androidx.compose.animation.core.tween(1400, easing = androidx.compose.animation.core.FastOutSlowInEasing))
    }
    Text(format(if (loading) tick else shown.value.toDouble()), color = color, fontWeight = fontWeight, fontSize = fontSize, maxLines = 1)
}

@Composable
internal fun StatsCard(title: String, trailing: String? = null, content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxWidth().clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
            trailing?.let { Text(it, color = ZelefinCyan, fontWeight = FontWeight.SemiBold, fontSize = 13.sp) }
        }
        content()
    }
}

@Composable
private fun Caption(text: String) = Text(text, color = ZelefinMuted, fontSize = 12.sp, fontWeight = FontWeight.Medium)

@Composable
private fun FactTile(value: String, label: String, modifier: Modifier) {
    Column(
        modifier.clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.06f)).padding(vertical = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(value, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 18.sp, maxLines = 1)
        Text(label, color = ZelefinMuted, fontSize = 11.sp, maxLines = 1)
    }
}

/** Smooth area curve with a dot per point and the peak picked out. */
@Composable
private fun SmoothChart(bars: List<WatchBar>, height: Dp, thin: Boolean) {
    if (bars.isEmpty()) return
    val accent = ZelefinCyan
    val peak = bars.maxOf { it.seconds }.coerceAtLeast(1.0)
    val peakIndex = bars.indices.maxByOrNull { bars[it].seconds } ?: 0
    Column {
        Canvas(Modifier.fillMaxWidth().height(height)) {
            val padX = 10.dp.toPx()
            val padY = 12.dp.toPx()
            val step = if (bars.size > 1) (size.width - 2 * padX) / (bars.size - 1) else 0f
            val pts = bars.mapIndexed { i, b ->
                Offset(padX + step * i, padY + (size.height - 2 * padY) * (1f - (b.seconds / peak).toFloat()))
            }
            val dash = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(6f, 8f))
            repeat(3) { g ->
                val y = padY + (size.height - 2 * padY) * g / 2f
                drawLine(Color.White.copy(alpha = 0.1f), Offset(0f, y), Offset(size.width, y), strokeWidth = 1.dp.toPx(), pathEffect = dash)
            }
            val line = Path().apply {
                moveTo(pts[0].x, pts[0].y)
                for (i in 1 until pts.size) {
                    val mid = (pts[i - 1].x + pts[i].x) / 2f
                    cubicTo(mid, pts[i - 1].y, mid, pts[i].y, pts[i].x, pts[i].y)
                }
            }
            val area = Path().apply {
                addPath(line)
                lineTo(pts.last().x, size.height)
                lineTo(pts.first().x, size.height)
                close()
            }
            drawPath(area, Brush.verticalGradient(listOf(accent.copy(alpha = 0.38f), accent.copy(alpha = 0.02f))))
            drawPath(line, accent, style = Stroke(width = 3.dp.toPx(), cap = StrokeCap.Round))
            pts.forEachIndexed { i, p ->
                if (bars.size <= 14 || i == peakIndex) {
                    if (i == peakIndex) {
                        drawCircle(Color.White, 6.dp.toPx(), p)
                        drawCircle(accent, 3.5.dp.toPx(), p)
                    } else {
                        drawCircle(accent, 3.dp.toPx(), p)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 6.dp)) {
            bars.forEachIndexed { i, b ->
                Text(
                    if (!thin || i % (bars.size / 6).coerceAtLeast(1) == 0) b.label else "",
                    modifier = Modifier.weight(1f), textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Clip,
                    color = if (i == peakIndex) ZelefinCyan else ZelefinMuted,
                    fontWeight = if (i == peakIndex) FontWeight.Bold else FontWeight.Normal,
                    fontSize = 9.sp,
                )
            }
        }
    }
}

/** Vertical pill gauges that fill from the bottom; the busiest one is solid accent. */
@Composable
private fun PillColumns(bars: List<WatchBar>, height: Dp) {
    val peak = bars.maxOfOrNull { it.seconds }?.coerceAtLeast(1.0) ?: 1.0
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        bars.forEach { bar ->
            val fraction = (bar.seconds / peak).toFloat()
            val top = fraction >= 1f
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.fillMaxWidth().height(height).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.07f)), contentAlignment = Alignment.BottomCenter) {
                    Box(
                        Modifier.fillMaxWidth().height((height * fraction).coerceAtLeast(if (bar.seconds > 0) 16.dp else 0.dp))
                            .clip(RoundedCornerShape(50))
                            .background(if (top) ZelefinCyan else ZelefinCyan.copy(alpha = 0.45f)),
                    )
                }
                Text(bar.label, color = if (top) ZelefinCyan else ZelefinMuted, fontWeight = if (top) FontWeight.Bold else FontWeight.Normal, fontSize = 10.sp, maxLines = 1)
            }
        }
    }
}

@Composable
internal fun MeterRow(label: String, fraction: Double, trailing: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(label, color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp, modifier = Modifier.width(78.dp), maxLines = 1)
        Box(Modifier.weight(1f).height(10.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.08f))) {
            Box(Modifier.fillMaxWidth(fraction.toFloat().coerceIn(0.02f, 1f)).height(10.dp).clip(RoundedCornerShape(50)).background(ZelefinCyan))
        }
        Text(trailing, color = ZelefinMuted, fontSize = 12.sp, modifier = Modifier.width(44.dp), maxLines = 1, textAlign = TextAlign.End)
    }
}

@Composable
private fun RankedCard(title: String, rows: List<WatchRanked>, detail: (WatchRanked) -> String) {
    if (rows.isEmpty()) return
    val peak = rows.maxOf { it.seconds }.coerceAtLeast(1.0)
    StatsCard(title) {
        rows.forEachIndexed { index, row ->
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(
                        Modifier.size(24.dp).clip(RoundedCornerShape(50)).background(if (index == 0) ZelefinCyan else ZelefinCyan.copy(alpha = 0.16f)),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("${index + 1}", color = if (index == 0) Color.White else ZelefinCyan, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                    }
                    Text(row.name, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    Text(detail(row), color = ZelefinMuted, fontSize = 12.sp, maxLines = 1)
                }
                Box(Modifier.fillMaxWidth().height(7.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.08f))) {
                    Box(
                        Modifier.fillMaxWidth((row.seconds / peak).toFloat().coerceIn(0.04f, 1f)).height(7.dp)
                            .clip(RoundedCornerShape(50)).background(ZelefinCyan.copy(alpha = if (index == 0) 1f else 0.6f)),
                    )
                }
            }
        }
    }
}

@Composable
private fun LibraryProgressCards(l: WatchLibraryProgress) {
    // 0 to 1, so every number, ring and the gauge climb to their totals together.
    val reveal = remember { androidx.compose.animation.core.Animatable(0f) }
    LaunchedEffect(l) {
        reveal.snapTo(0f)
        reveal.animateTo(1f, androidx.compose.animation.core.tween(1400, easing = androidx.compose.animation.core.FastOutSlowInEasing))
    }
    val r = reveal.value
    fun shown(n: Int) = Math.round(n * r)
    val watched = l.moviesWatched + l.episodesWatched
    val total = l.moviesTotal + l.episodesTotal
    val overall = if (total > 0) (watched.toFloat() / total).coerceIn(0f, 1f) else 0f
    StatsCard("Overall Progress") {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("${shown(watched)} / $total", color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
                Caption("movies and episodes watched")
                Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Filled.PlayCircle, contentDescription = null, tint = ZelefinCyan, modifier = Modifier.size(18.dp))
                    Text("${shown(l.inProgress)} in progress", color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp)
                }
            }
            Gauge(overall * r, Modifier.width(150.dp).height(84.dp))
        }
    }
    StatsCard("Library Progress") {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            Rings(
                listOf(ratio(l.moviesWatched, l.moviesTotal), ratio(l.episodesWatched, l.episodesTotal), ratio(l.showsStarted, l.showsTotal)).map { it * r },
                Modifier.size(118.dp),
            )
            Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.weight(1f)) {
                RingLegend(1f, "Movies", shown(l.moviesWatched), l.moviesTotal)
                RingLegend(0.65f, "Episodes", shown(l.episodesWatched), l.episodesTotal)
                RingLegend(0.4f, "Shows started", shown(l.showsStarted), l.showsTotal)
            }
        }
    }
}

private fun ratio(part: Int, whole: Int): Float = if (whole > 0) (part.toFloat() / whole).coerceIn(0f, 1f) else 0f

@Composable
private fun RingLegend(alpha: Float, title: String, watched: Int, total: Int) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(10.dp).clip(RoundedCornerShape(50)).background(ZelefinCyan.copy(alpha = alpha)))
        Column {
            Text(title, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            Text(
                if (total > 0) "$watched of $total · ${WatchFormat.percent(ratio(watched, total).toDouble())}" else "$watched",
                color = ZelefinMuted, fontSize = 11.sp, maxLines = 1,
            )
        }
    }
}

/** A semicircle meter with a round-capped fill and the percentage in the middle. */
@Composable
private fun Gauge(fraction: Float, modifier: Modifier) {
    val accent = ZelefinCyan
    Box(modifier, contentAlignment = Alignment.BottomCenter) {
        Canvas(Modifier.fillMaxSize()) {
            val line = size.width * 0.14f
            val diameter = size.width - line
            val topLeft = Offset(line / 2, line / 2)
            val arcSize = Size(diameter, diameter)
            drawArc(accent.copy(alpha = 0.18f), 180f, 180f, false, topLeft, arcSize, style = Stroke(line, cap = StrokeCap.Round))
            drawArc(accent, 180f, 180f * fraction.coerceAtLeast(0.005f), false, topLeft, arcSize, style = Stroke(line, cap = StrokeCap.Round))
        }
        Text(WatchFormat.percent(fraction.toDouble()), color = Color.White, fontWeight = FontWeight.Bold, fontSize = 22.sp, modifier = Modifier.padding(bottom = 2.dp))
    }
}

/** Concentric rings, outermost first, each filled clockwise from the top. */
@Composable
private fun Rings(values: List<Float>, modifier: Modifier) {
    val accent = ZelefinCyan
    Canvas(modifier) {
        val line = size.minDimension * 0.1f
        val gap = size.minDimension * 0.03f
        values.forEachIndexed { i, v ->
            val inset = i * (line + gap) + line / 2
            val d = size.minDimension - 2 * inset
            val topLeft = Offset(inset, inset)
            val arc = Size(d, d)
            drawArc(accent.copy(alpha = 0.14f), 0f, 360f, false, topLeft, arc, style = Stroke(line))
            drawArc(accent.copy(alpha = listOf(1f, 0.65f, 0.4f)[minOf(i, 2)]), -90f, 360f * v.coerceAtLeast(0.005f), false, topLeft, arc, style = Stroke(line, cap = StrokeCap.Round))
        }
    }
}

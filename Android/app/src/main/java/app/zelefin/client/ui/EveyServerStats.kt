package app.zelefin.client.ui

import androidx.compose.material.icons.filled.TheaterComedy
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.Icons
import java.time.format.TextStyle
import app.zelefin.client.evey.myStats
import app.zelefin.client.evey.EveyMyStats
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Alignment
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.background
import android.text.format.DateUtils
import android.text.format.Formatter
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.WatchBar
import app.zelefin.client.ZelefinModel
import app.zelefin.client.evey.EveyServerStats
import app.zelefin.client.evey.serverStats
import java.util.Locale
import kotlin.coroutines.cancellation.CancellationException

/** The server's figures, as cards inside the Stats page. */
@Composable
internal fun EveyServerStatsSection(model: ZelefinModel) {
    var stats by remember { mutableStateOf<EveyServerStats?>(null) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(attempt) {
        failed = false
        try {
            stats = model.eveyOrNull()?.serverStats()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
        }
    }

    val found = stats
    if (found == null) {
        Text(
            if (failed) "Couldn't load server stats. Tap to try again." else "Loading…",
            color = ZelefinMuted,
            fontSize = 16.sp,
            modifier = Modifier.clickable(enabled = failed) { attempt++ },
        )
        return
    }
    val context = LocalContext.current
    fun size(bytes: Long) = Formatter.formatFileSize(context, bytes)
    fun hours(ms: Long) = if (ms < 3_600_000) "${ms / 60_000} min" else String.format(Locale.getDefault(), "%.1f h", ms / 3_600_000.0)
    fun plays(count: Int) = "$count ${if (count == 1) "play" else "plays"}"

    StatsCard("All Time") {
        FigureRow("Plays", "${found.plays}")
        FigureRow("Watch time", hours(found.watchMs))
        FigureRow("Users", "${found.users}")
        FigureRow("Titles", "${found.titles}")
        FigureRow("Library size", size(found.librarySize))
    }
    found.load?.let { load ->
        StatsCard("Right Now") {
            FigureRow("Streams", if (load.transcodes > 0) "${load.streams} (${load.transcodes} transcoding)" else "${load.streams}")
            FigureRow("CPU", "${Math.round(load.cpu)}%")
            FigureRow("Memory", "${Math.round(load.memory)}%")
            FigureRow("Network", "↓ ${size(load.networkIn)}/s  ↑ ${size(load.networkOut)}/s")
            FigureRow("Disk", "Read ${size(load.diskRead)}/s  Write ${size(load.diskWrite)}/s")
            if (load.storageTotal > 0) {
                FigureRow("Storage", "${size(load.storageUsed)} of ${size(load.storageTotal)}")
                LinearProgressIndicator(
                    progress = { (load.storageUsed.toFloat() / load.storageTotal).coerceIn(0f, 1f) },
                    modifier = Modifier.fillMaxWidth(),
                    color = ZelefinCyan,
                )
            }
        }
    }
    if (found.popular.isNotEmpty()) {
        StatsCard("Most Popular") {
            found.popular.forEach { FigureRow(it.name, "${plays(it.plays)} · ${it.viewers} ${if (it.viewers == 1) "viewer" else "viewers"}") }
        }
    }
    if (found.viewers.isNotEmpty()) {
        StatsCard("Active Users") {
            found.viewers.forEach { FigureRow(it.name, "${plays(it.plays)} · ${hours(it.watchMs)}") }
        }
    }
    if (found.recent.isNotEmpty()) {
        StatsCard("Recent Activity") {
            found.recent.forEach { play ->
                val whenPlayed = play.startedAt?.let { DateUtils.getRelativeTimeSpanString(it).toString() }.orEmpty()
                Column {
                    Text(play.title, color = Color.White, fontSize = 14.sp)
                    Text(
                        listOf(play.user, play.device, whenPlayed).filter { it.isNotEmpty() }.joinToString(" · "),
                        color = ZelefinMuted,
                        fontSize = 12.sp,
                    )
                }
            }
        }
    }
}

@Composable
private fun FigureRow(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(label, color = Color.White, fontSize = 14.sp, modifier = Modifier.weight(1f))
        Text(value, color = ZelefinMuted, fontSize = 14.sp)
    }
}

/** Written as the web writes it, so the two read the same. */
private fun watched(ms: Long): String {
    val minutes = ms / 60_000
    return when {
        ms > 0 && minutes == 0L -> "< 1m"
        minutes >= 60 -> "${minutes / 60}h ${minutes % 60}m"
        else -> "${minutes}m"
    }
}

/** Loads the profile's own Evey figures; `retry` is non-null when the load failed. */
@Composable
private fun rememberMyStats(model: ZelefinModel): Pair<EveyMyStats?, (() -> Unit)?> {
    var stats by remember { mutableStateOf<EveyMyStats?>(null) }
    var failed by remember { mutableStateOf(false) }
    var attempt by remember { mutableIntStateOf(0) }
    LaunchedEffect(attempt) {
        failed = false
        try {
            stats = model.eveyOrNull()?.myStats()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            failed = true
        }
    }
    return stats to if (failed) ({ attempt++ }) else null
}

@Composable
private fun StatsNote(retry: (() -> Unit)?, loaded: Boolean) {
    Text(
        when {
            retry != null -> "Couldn't load your stats. Tap to try again."
            loaded -> "Watch something and your stats will show up here."
            else -> "Loading…"
        },
        color = ZelefinMuted,
        fontSize = 14.sp,
        modifier = Modifier.clickable(enabled = retry != null) { retry?.invoke() }.padding(vertical = 8.dp),
    )
}

/** My Stats on Evey: the same figures as the web's /profile/stats. */
@Composable
internal fun EveyMyStatsSection(model: ZelefinModel) {
    val (stats, retry) = rememberMyStats(model)
    if (stats == null || stats.plays == 0) {
        StatsNote(retry, stats != null)
        return
    }
    StatsCard("All Time") {
        FigureRow("Watch time", watched(stats.watchMs))
        FigureRow("Plays", "${stats.plays}")
        FigureRow("Titles watched", "${stats.titles}")
        FigureRow("Favorite genre", stats.favouriteGenre)
    }
    if (stats.genres.isNotEmpty()) {
        StatsCard("Genres") {
            stats.genres.forEach { genre ->
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FigureRow(genre.name, "${genre.percent}%")
                    LinearProgressIndicator(
                        progress = { (genre.percent / 100f).coerceIn(0f, 1f) },
                        modifier = Modifier.fillMaxWidth(),
                        color = ZelefinCyan,
                    )
                }
            }
        }
    }
    StatsCard("Monthly Activity", trailing = "Hours") {
        val top = stats.months.maxOf { it.watchMs }.coerceAtLeast(1)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
            stats.months.forEach { entry ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    val hours = entry.watchMs / 3_600_000.0
                    Text(if (entry.watchMs > 0) String.format(Locale.getDefault(), "%.1f", hours) else "", color = ZelefinMuted, fontSize = 9.sp, maxLines = 1)
                    Box(
                        Modifier.fillMaxWidth().height((120f * entry.watchMs / top).coerceAtLeast(2f).dp)
                            .clip(RoundedCornerShape(4.dp)).background(ZelefinCyan),
                    )
                    Text(entry.month.month.getDisplayName(TextStyle.NARROW, Locale.getDefault()), color = ZelefinMuted, fontSize = 11.sp)
                }
            }
        }
    }
    if (stats.mostPlayed.isNotEmpty()) {
        StatsCard("Most Played") {
            stats.mostPlayed.forEach {
                FigureRow(it.name, "${it.plays} ${if (it.plays == 1) "play" else "plays"} · ${watched(it.watchMs)}")
            }
        }
    }
}

/** The Library page's Stats section on Evey. */
@Composable
internal fun EveyStatsPreview(model: ZelefinModel, width: androidx.compose.ui.unit.Dp, onOpen: () -> Unit) {
    val (stats, retry) = rememberMyStats(model)
    if (stats == null || stats.plays == 0) {
        StatsNote(retry, stats != null)
        return
    }
    if (width >= WideStatsWidth) {
        Column(Modifier.clip(StatsCardShape).clickable(onClick = onOpen), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                FavouriteTile("Watch time", watched(stats.watchMs), Icons.Filled.Schedule, Modifier.weight(1f))
                FavouriteTile("Plays", "${stats.plays}", Icons.Filled.PlayArrow, Modifier.weight(1f))
                FavouriteTile("Titles watched", "${stats.titles}", Icons.Filled.Movie, Modifier.weight(1f))
                FavouriteTile("Top genre", stats.favouriteGenre, Icons.Filled.TheaterComedy, Modifier.weight(1f))
            }
            DashCardRows(eveyCards(stats), width)
        }
        return
    }
    Column(Modifier.clickable(onClick = onOpen), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            FavouriteTile("Watch time", watched(stats.watchMs), Icons.Filled.Schedule, Modifier.weight(1f))
            FavouriteTile("Plays", "${stats.plays}", Icons.Filled.PlayArrow, Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            FavouriteTile("Titles watched", "${stats.titles}", Icons.Filled.Movie, Modifier.weight(1f))
            FavouriteTile("Top genre", stats.favouriteGenre, Icons.Filled.TheaterComedy, Modifier.weight(1f))
        }
    }
}

private fun eveyCards(stats: EveyMyStats): List<DashCard> = buildList {
    if (stats.mostPlayed.isNotEmpty()) {
        val shown = stats.mostPlayed.take(3)
        val peak = shown.maxOf { it.watchMs }.coerceAtLeast(1)
        add(DashCard("Most Played") { shown.forEach { DashRow(it.name, watched(it.watchMs), it.watchMs.toDouble() / peak) } })
    }
    if (stats.genres.isNotEmpty()) {
        add(DashCard("Genres") { stats.genres.take(3).forEach { DashRow(it.name, "${it.percent}%", it.percent / 100.0) } })
    }
    if (stats.months.any { it.watchMs > 0 }) {
        add(DashCard("Monthly Activity") {
            DashColumns(stats.months.map { WatchBar(it.month.month.getDisplayName(TextStyle.NARROW, Locale.getDefault()), it.watchMs / 1000.0) })
        })
    }
}

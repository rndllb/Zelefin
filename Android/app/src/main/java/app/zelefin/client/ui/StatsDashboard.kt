package app.zelefin.client.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.WatchBar
import app.zelefin.client.WatchFormat
import app.zelefin.client.WatchRanked
import app.zelefin.client.WatchStatsSummary

/** The Library Stats section at this width or more is a dashboard, as on iPad, instead of the phone's tiles stretched out. */
internal val WideStatsWidth = 668.dp
private val Gap = 12.dp

/** One small panel of the dashboard. */
internal class DashCard(val title: String, val content: @Composable ColumnScope.() -> Unit)

@Composable
internal fun StatsDashboard(s: WatchStatsSummary, width: Dp, loading: Boolean = false) {
    Column(verticalArrangement = Arrangement.spacedBy(Gap)) {
        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(Gap)) {
            HeroTile(s, Modifier.weight(1f).fillMaxHeight(), tall = true)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Gap)) {
                Row(horizontalArrangement = Arrangement.spacedBy(Gap)) {
                    CountTile(s.episodes.toDouble(), "Episodes", Icons.Filled.SmartDisplay, Modifier.weight(1f), fontSize = 20.sp)
                    CountTile(s.shows.toDouble(), "Shows", Icons.Filled.Tv, Modifier.weight(1f), fontSize = 20.sp)
                    CountTile(s.movies.toDouble(), "Movies", Icons.Filled.Movie, Modifier.weight(1f), fontSize = 20.sp)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(Gap)) {
                    CountTile(s.habits.averageSecondsPerActiveDay, "Per active day", Icons.Filled.Schedule, Modifier.weight(1f), fontSize = 20.sp, tickMax = 20_000.0) {
                        // "2h 29m": the full wording is too wide for this tile in portrait.
                        WatchFormat.duration(it).replace(" h", "h").replace(" min", "m")
                    }
                    CountTile(s.habits.activeDays.toDouble(), "Active days", Icons.Filled.EventAvailable, Modifier.weight(1f), fontSize = 20.sp)
                    CountTile(s.habits.longestStreak.toDouble(), "Day streak", Icons.Filled.LocalFireDepartment, Modifier.weight(1f), fontSize = 20.sp)
                }
            }
        }
        DashCardRows(if (loading) loadingCards else cards(s), width)
    }
}

private val loadingCards = listOf("Top Shows", "Top Movies", "Top Genres", "By day of the week", "Time of day", "Highlights")
    .map { DashCard(it) { SkeletonLines(5) } }

/** Cards with nothing to say are left out, and the rest close up. */
private fun cards(s: WatchStatsSummary): List<DashCard> = buildList {
    fun ranked(title: String, rows: List<WatchRanked>) {
        if (rows.isEmpty()) return
        val peak = rows.maxOf { it.seconds }.coerceAtLeast(1.0)
        add(DashCard(title) { rows.take(3).forEach { DashRow(it.name, WatchFormat.duration(it.seconds), it.seconds / peak) } })
    }
    ranked("Top Shows", s.topShows)
    ranked("Top Movies", s.topMovies)
    ranked("Top Genres", s.topGenres)
    if (s.habits.activeDays > 0) {
        add(DashCard("By day of the week") { DashColumns(s.habits.weekdays.map { it.copy(label = it.label.take(3)) }) })
        add(DashCard("Time of day") {
            val total = s.habits.dayParts.sumOf { it.seconds }.coerceAtLeast(1.0)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.SpaceEvenly) {
                s.habits.dayParts.forEach { part ->
                    Box(Modifier.padding(vertical = 5.dp)) { MeterRow(part.label, part.seconds / total, WatchFormat.percent(part.seconds / total)) }
                }
            }
        })
    }
    // The streak has its own tile, and the two cards before this one show the favourite day and time.
    val facts = s.highlights.filter { it.title !in setOf("Longest streak", "Favourite day", "Usually watching") }
    if (facts.isNotEmpty()) {
        add(DashCard("Highlights") {
            facts.forEach { fact ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatIcon(highlightIcon(fact.title))
                    Column {
                        Text(fact.title, color = ZelefinMuted, fontSize = 12.sp, maxLines = 1)
                        Text(fact.detail, color = Color.White, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        })
    }
}

/** Rows of equally tall cards. A last row that isn't full shares the width, so no gap is left. */
@Composable
internal fun DashCardRows(cards: List<DashCard>, width: Dp) {
    Column(verticalArrangement = Arrangement.spacedBy(Gap)) {
        cards.chunked(if (width >= 968.dp) 3 else 2).forEach { row ->
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(Gap)) {
                row.forEach { card ->
                    Column(
                        Modifier.weight(1f).fillMaxHeight().clip(StatsCardShape).background(MaterialTheme.colorScheme.surfaceContainerHigh).padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Text(card.title, color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = 15.sp, maxLines = 1)
                        card.content(this)
                    }
                }
            }
        }
    }
}

/** A name and its figure over a bar from 0 to 1. */
@Composable
internal fun DashRow(name: String, detail: String, fraction: Double) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(name, color = Color.White, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            Text(detail, color = ZelefinMuted, fontSize = 12.sp, maxLines = 1)
        }
        Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.08f))) {
            if (fraction > 0) {
                Box(Modifier.fillMaxWidth(fraction.toFloat().coerceIn(0.03f, 1f)).height(6.dp).clip(RoundedCornerShape(50)).background(ZelefinCyan))
            }
        }
    }
}

/** Pill columns that fill from the bottom, the tallest in solid accent. They take the card's spare height. */
@Composable
internal fun ColumnScope.DashColumns(bars: List<WatchBar>) {
    val peak = bars.maxOfOrNull { it.seconds }?.coerceAtLeast(1.0) ?: 1.0
    Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        bars.forEach { bar ->
            val fraction = (bar.seconds / peak).toFloat()
            val top = fraction >= 1f
            Column(Modifier.weight(1f).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(
                    Modifier.weight(1f).heightIn(min = 90.dp).widthIn(max = 26.dp).fillMaxWidth().clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.07f)),
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    if (bar.seconds > 0) {
                        Box(
                            Modifier.fillMaxWidth().fillMaxHeight(fraction.coerceAtLeast(0.14f)).clip(RoundedCornerShape(50))
                                .background(if (top) ZelefinCyan else ZelefinCyan.copy(alpha = 0.45f)),
                        )
                    }
                }
                Text(bar.label, color = if (top) ZelefinCyan else ZelefinMuted, fontWeight = if (top) FontWeight.Bold else FontWeight.Normal, fontSize = 11.sp, maxLines = 1)
            }
        }
    }
}

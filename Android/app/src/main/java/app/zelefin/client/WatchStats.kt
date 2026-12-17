package app.zelefin.client

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.util.Locale

/** A top-billed actor or a director credited on a watched title. */
@kotlinx.serialization.Serializable
data class WatchPerson(val id: String, val name: String, val isDirector: Boolean, val imageTag: String? = null)

/**
 * One watched movie or episode. Servers keep a title's last play date and play count, not every play,
 * so a title counts in the period of its last play and rewatches only add up in All Time.
 */
@kotlinx.serialization.Serializable
data class WatchRecord(
    val id: String,
    val title: String,
    val isEpisode: Boolean,
    val seriesId: String?,
    val seriesName: String?,
    val runtimeSeconds: Double,
    @kotlinx.serialization.Serializable(with = InstantSerializer::class)
    val playedAt: Instant?,
    val playCount: Int,
    val genres: List<String>,
    val year: Int?,
    val people: List<WatchPerson>,
) {
    val groupKey: String get() = if (isEpisode) seriesId ?: seriesName ?: id else id
    val groupName: String get() = if (isEpisode) seriesName ?: title else title
    val plays: Int get() = maxOf(1, playCount)
}

object InstantSerializer : kotlinx.serialization.KSerializer<Instant> {
    override val descriptor = kotlinx.serialization.descriptors.PrimitiveSerialDescriptor("Instant", kotlinx.serialization.descriptors.PrimitiveKind.LONG)
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: Instant) = encoder.encodeLong(value.toEpochMilli())
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): Instant = Instant.ofEpochMilli(decoder.decodeLong())
}

@kotlinx.serialization.Serializable
data class WatchLibraryTotals(val movies: Int = 0, val shows: Int = 0, val episodes: Int = 0, val inProgress: Int = 0)

enum class WatchPeriod(val title: String, val sentence: String, val days: Int?) {
    Week("Week", "Past 7 days", 7),
    Month("Month", "Past 30 days", 30),
    Year("Year", "Past 12 months", 365),
    All("All Time", "All time", null),
}

data class WatchRanked(val id: String, val name: String, val seconds: Double, val count: Int, val imageTag: String? = null)

data class WatchBar(val label: String, val seconds: Double)

data class WatchHighlight(val title: String, val detail: String)

data class WatchHabits(
    val weekdays: List<WatchBar> = emptyList(),
    val dayParts: List<WatchBar> = emptyList(),
    val busiestWeekday: String? = null,
    val favouriteDayPart: String? = null,
    val activeDays: Int = 0,
    val averageSecondsPerActiveDay: Double = 0.0,
    val longestStreak: Int = 0,
)

data class WatchTaste(val decades: List<WatchRanked> = emptyList(), val summary: String? = null)

data class WatchLibraryProgress(
    val moviesWatched: Int = 0,
    val moviesTotal: Int = 0,
    val episodesWatched: Int = 0,
    val episodesTotal: Int = 0,
    val showsStarted: Int = 0,
    val showsTotal: Int = 0,
    val inProgress: Int = 0,
)

data class WatchStatsSummary(
    val period: WatchPeriod = WatchPeriod.Week,
    val seconds: Double = 0.0,
    val episodes: Int = 0,
    val shows: Int = 0,
    val movies: Int = 0,
    val changeVersusPrevious: Double? = null,
    val chart: List<WatchBar> = emptyList(),
    val habits: WatchHabits = WatchHabits(),
    val topShows: List<WatchRanked> = emptyList(),
    val topMovies: List<WatchRanked> = emptyList(),
    val topGenres: List<WatchRanked> = emptyList(),
    val topActors: List<WatchRanked> = emptyList(),
    val topDirectors: List<WatchRanked> = emptyList(),
    val taste: WatchTaste = WatchTaste(),
    val onRepeat: List<WatchRanked> = emptyList(),
    val highlights: List<WatchHighlight> = emptyList(),
    val library: WatchLibraryProgress = WatchLibraryProgress(),
) {
    val isEmpty: Boolean get() = episodes == 0 && movies == 0
}

object WatchStatsEngine {
    fun summary(
        records: List<WatchRecord>,
        totals: WatchLibraryTotals,
        period: WatchPeriod,
        now: Instant = Instant.now(),
        zone: ZoneId = ZoneId.systemDefault(),
    ): WatchStatsSummary {
        val today = now.atZone(zone).toLocalDate()
        val windowStart = period.days?.let { today.minusDays((it - 1).toLong()).atStartOfDay(zone).toInstant() }
        val inWindow = records.filter { record ->
            if (windowStart == null) return@filter true
            val at = record.playedAt ?: return@filter false
            !at.isBefore(windowStart) && !at.isAfter(now)
        }
        fun weight(r: WatchRecord) = r.runtimeSeconds * if (period == WatchPeriod.All) r.plays else 1

        val seconds = inWindow.sumOf(::weight)
        val change = if (windowStart != null && period.days != null) {
            val previousStart = windowStart.minus(period.days.toLong(), ChronoUnit.DAYS)
            val before = records.filter { r -> r.playedAt?.let { it >= previousStart && it < windowStart } == true }.sumOf(::weight)
            if (before > 0) (seconds - before) / before else null
        } else {
            null
        }
        val genres = rankGenres(inWindow, ::weight)
        val habits = habits(inWindow, zone, ::weight)
        return WatchStatsSummary(
            period = period,
            seconds = seconds,
            episodes = inWindow.count { it.isEpisode },
            movies = inWindow.count { !it.isEpisode },
            shows = inWindow.filter { it.isEpisode }.map { it.groupKey }.toSet().size,
            changeVersusPrevious = change,
            chart = chart(inWindow, period, today, zone, ::weight),
            habits = habits,
            topShows = top(inWindow.filter { it.isEpisode }, { it.groupKey }, { it.groupName }, ::weight),
            topMovies = top(inWindow.filter { !it.isEpisode }, { it.id }, { it.title }, ::weight),
            topGenres = genres,
            topActors = people(inWindow, directors = false, ::weight),
            topDirectors = people(inWindow, directors = true, ::weight),
            taste = taste(inWindow, genres, ::weight),
            onRepeat = onRepeat(records),
            highlights = highlights(inWindow, zone, habits, ::weight),
            library = WatchLibraryProgress(
                moviesWatched = records.filter { !it.isEpisode }.map { it.id }.toSet().size,
                moviesTotal = totals.movies,
                episodesWatched = records.filter { it.isEpisode }.map { it.id }.toSet().size,
                episodesTotal = totals.episodes,
                showsStarted = records.filter { it.isEpisode }.map { it.groupKey }.toSet().size,
                showsTotal = totals.shows,
                inProgress = totals.inProgress,
            ),
        )
    }

    private fun chart(
        records: List<WatchRecord>,
        period: WatchPeriod,
        today: LocalDate,
        zone: ZoneId,
        weight: (WatchRecord) -> Double,
    ): List<WatchBar> = when (period) {
        WatchPeriod.Week, WatchPeriod.Month -> {
            val days = period.days ?: 7
            val buckets = HashMap<LocalDate, Double>()
            records.forEach { r -> r.playedAt?.let { buckets.merge(it.atZone(zone).toLocalDate(), weight(r), Double::plus) } }
            (0 until days).map { offset ->
                val day = today.minusDays((days - 1 - offset).toLong())
                val label = if (period == WatchPeriod.Week) day.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.getDefault()) else day.dayOfMonth.toString()
                WatchBar(label, buckets[day] ?: 0.0)
            }
        }
        WatchPeriod.Year -> {
            val thisMonth = today.withDayOfMonth(1)
            val buckets = HashMap<LocalDate, Double>()
            records.forEach { r -> r.playedAt?.let { buckets.merge(it.atZone(zone).toLocalDate().withDayOfMonth(1), weight(r), Double::plus) } }
            (0 until 12).map { offset ->
                val month = thisMonth.minusMonths((11 - offset).toLong())
                WatchBar(month.month.getDisplayName(TextStyle.SHORT, Locale.getDefault()), buckets[month] ?: 0.0)
            }
        }
        WatchPeriod.All -> {
            val buckets = HashMap<Int, Double>()
            records.forEach { r -> r.playedAt?.let { buckets.merge(it.atZone(zone).year, weight(r), Double::plus) } }
            val first = buckets.keys.minOrNull()
            if (first == null) emptyList() else (first..maxOf(first, today.year)).map { WatchBar(it.toString(), buckets[it] ?: 0.0) }
        }
    }

    private fun habits(records: List<WatchRecord>, zone: ZoneId, weight: (WatchRecord) -> Double): WatchHabits {
        val weekday = DoubleArray(7)
        val part = DoubleArray(4)
        val days = HashSet<LocalDate>()
        var total = 0.0
        records.forEach { r ->
            val at: ZonedDateTime = r.playedAt?.atZone(zone) ?: return@forEach
            val w = weight(r)
            total += w
            weekday[at.dayOfWeek.value - 1] += w
            part[when (at.hour) { in 5..11 -> 0; in 12..16 -> 1; in 17..21 -> 2; else -> 3 }] += w
            days += at.toLocalDate()
        }
        val partNames = listOf("Morning", "Afternoon", "Evening", "Night")
        val dayNames = DayOfWeek.entries.map { it.getDisplayName(TextStyle.FULL, Locale.getDefault()) }
        val sorted = days.sorted()
        var best = if (sorted.isEmpty()) 0 else 1
        var run = 1
        for (i in 1 until sorted.size) {
            run = if (ChronoUnit.DAYS.between(sorted[i - 1], sorted[i]) == 1L) run + 1 else 1
            best = maxOf(best, run)
        }
        return WatchHabits(
            weekdays = DayOfWeek.entries.mapIndexed { i, d -> WatchBar(d.getDisplayName(TextStyle.SHORT, Locale.getDefault()), weekday[i]) },
            dayParts = partNames.mapIndexed { i, n -> WatchBar(n, part[i]) },
            busiestWeekday = if (total > 0) dayNames[weekday.indices.maxBy { weekday[it] }] else null,
            favouriteDayPart = if (total > 0) partNames[part.indices.maxBy { part[it] }] else null,
            activeDays = days.size,
            averageSecondsPerActiveDay = if (days.isEmpty()) 0.0 else total / days.size,
            longestStreak = best,
        )
    }

    private fun top(
        records: List<WatchRecord>,
        key: (WatchRecord) -> String,
        name: (WatchRecord) -> String,
        weight: (WatchRecord) -> Double,
        limit: Int = 5,
    ): List<WatchRanked> = records.groupBy(key).map { (id, rows) ->
        WatchRanked(id, name(rows.first()), rows.sumOf(weight), rows.size)
    }.sortedWith(compareByDescending<WatchRanked> { it.seconds }.thenBy { it.name }).take(limit)

    private fun rankGenres(records: List<WatchRecord>, weight: (WatchRecord) -> Double): List<WatchRanked> {
        val seconds = HashMap<String, Double>()
        val counts = HashMap<String, Int>()
        records.forEach { r ->
            r.genres.toSet().forEach { g ->
                seconds.merge(g, weight(r), Double::plus)
                counts.merge(g, 1, Int::plus)
            }
        }
        return seconds.map { (g, s) -> WatchRanked(g, g, s, counts[g] ?: 0) }
            .sortedWith(compareByDescending<WatchRanked> { it.seconds }.thenBy { it.name }).take(8)
    }

    private fun people(records: List<WatchRecord>, directors: Boolean, weight: (WatchRecord) -> Double): List<WatchRanked> {
        val seconds = HashMap<String, Double>()
        val counts = HashMap<String, Int>()
        val names = HashMap<String, String>()
        val tags = HashMap<String, String>()
        records.forEach { r ->
            r.people.filter { it.isDirector == directors }.distinctBy { it.id }.forEach { p ->
                seconds.merge(p.id, weight(r), Double::plus)
                counts.merge(p.id, 1, Int::plus)
                names[p.id] = p.name
                p.imageTag?.let { tags[p.id] = it }
            }
        }
        return seconds.map { (id, s) -> WatchRanked(id, names.getValue(id), s, counts[id] ?: 0, tags[id]) }
            .sortedWith(compareByDescending<WatchRanked> { it.seconds }.thenBy { it.name }).take(5)
    }

    private fun taste(records: List<WatchRecord>, genres: List<WatchRanked>, weight: (WatchRecord) -> Double): WatchTaste {
        val seconds = HashMap<Int, Double>()
        val counts = HashMap<Int, Int>()
        records.forEach { r ->
            val year = r.year?.takeIf { it > 1800 } ?: return@forEach
            val decade = year / 10 * 10
            seconds.merge(decade, weight(r), Double::plus)
            counts.merge(decade, 1, Int::plus)
        }
        val decades = seconds.keys.sortedDescending().map { WatchRanked(it.toString(), "${it}s", seconds.getValue(it), counts[it] ?: 0) }
        val leading = genres.take(3).map { it.name }
        val favourite = decades.maxByOrNull { it.seconds }
        val summary = when {
            leading.isEmpty() -> null
            favourite != null && decades.size > 1 -> "You lean toward ${join(leading)}, with a soft spot for the ${favourite.name}."
            else -> "You lean toward ${join(leading)}."
        }
        return WatchTaste(decades, summary)
    }

    private fun join(items: List<String>): String = when (items.size) {
        0 -> ""
        1 -> items[0]
        2 -> "${items[0]} and ${items[1]}"
        else -> items.dropLast(1).joinToString(", ") + ", and " + items.last()
    }

    private fun onRepeat(records: List<WatchRecord>): List<WatchRanked> = records
        .filter { it.playCount > 1 && !it.isEpisode }
        .sortedWith(compareByDescending<WatchRecord> { it.playCount }.thenByDescending { it.playedAt ?: Instant.EPOCH })
        .distinctBy { it.id }
        .take(8)
        .map { WatchRanked(it.id, it.title, it.runtimeSeconds * it.playCount, it.playCount) }

    private fun highlights(
        records: List<WatchRecord>,
        zone: ZoneId,
        habits: WatchHabits,
        weight: (WatchRecord) -> Double,
    ): List<WatchHighlight> {
        if (records.isEmpty()) return emptyList()
        val out = mutableListOf<WatchHighlight>()
        val perDay = records.filter { it.playedAt != null }.groupBy { it.playedAt!!.atZone(zone).toLocalDate() }
        perDay.maxByOrNull { (_, rows) -> rows.sumOf(weight) }?.let { (day, rows) ->
            out += WatchHighlight("Busiest day", "$day · ${WatchFormat.duration(rows.sumOf(weight))}")
        }
        perDay.maxByOrNull { (_, rows) -> rows.count { it.isEpisode } }?.let { (day, rows) ->
            val eps = rows.count { it.isEpisode }
            if (eps >= 3) out += WatchHighlight("Biggest binge", "$eps episodes on $day")
        }
        if (habits.longestStreak >= 2) out += WatchHighlight("Longest streak", "${habits.longestStreak} days in a row")
        records.filter { !it.isEpisode }.maxByOrNull { it.runtimeSeconds }?.takeIf { it.runtimeSeconds > 0 }?.let {
            out += WatchHighlight("Longest movie", "${it.title} · ${WatchFormat.duration(it.runtimeSeconds)}")
        }
        habits.busiestWeekday?.let { out += WatchHighlight("Favourite day", it) }
        habits.favouriteDayPart?.let { out += WatchHighlight("Usually watching", it) }
        return out
    }
}

object WatchFormat {
    fun duration(seconds: Double): String {
        val minutes = Math.round(seconds / 60.0).toInt()
        if (minutes < 60) return "${maxOf(0, minutes)} min"
        val hours = minutes / 60
        val rest = minutes % 60
        return if (hours >= 100 || rest == 0) "$hours h" else "$hours h $rest min"
    }

    fun hours(seconds: Double): String {
        val h = seconds / 3600.0
        return if (h >= 100) Math.round(h).toString() else String.format(Locale.getDefault(), "%.1f", h).removeSuffix(".0").removeSuffix(",0")
    }

    fun percent(value: Double): String = "${Math.round(value * 100)}%"
}

/** A person row as a server sends it, before it is narrowed to the cast and directors Stats uses. */
data class WatchCredit(val id: String, val name: String?, val type: String, val imageTag: String?)

/** Directors plus the six top-billed actors, so guest cast cannot flood the actor ranking. */
fun watchPeople(credits: List<WatchCredit>): List<WatchPerson> {
    val mapped = credits.mapNotNull { c ->
        val name = c.name?.trim().orEmpty()
        if (name.isEmpty() || c.id.isEmpty()) return@mapNotNull null
        when (c.type.lowercase()) {
            "director" -> WatchPerson(c.id, name, true, c.imageTag)
            "actor", "gueststar" -> WatchPerson(c.id, name, false, c.imageTag)
            else -> null
        }
    }
    return mapped.filter { it.isDirector } + mapped.filter { !it.isDirector }.take(6)
}

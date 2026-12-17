package app.zelefin.client.evey

import app.zelefin.core.bool
import app.zelefin.core.objects
import app.zelefin.core.str
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

// Evey's own figures for the whole server, which only an administrator may see (iOS `EveyServerStats`).

data class EveyServerTitle(val name: String, val plays: Int, val viewers: Int)

data class EveyServerViewer(val name: String, val plays: Int, val watchMs: Long)

data class EveyServerPlay(val title: String, val user: String, val device: String, val startedAt: Long?)

/** The newest reading of the server's load. */
data class EveyServerLoad(
    val streams: Int,
    val transcodes: Int,
    val cpu: Double,
    val memory: Double,
    val networkIn: Long,
    val networkOut: Long,
    val diskRead: Long,
    val diskWrite: Long,
    val storageUsed: Long,
    val storageTotal: Long,
)

data class EveyServerStats(
    val plays: Int,
    val watchMs: Long,
    val users: Int,
    val titles: Int,
    val librarySize: Long,
    val popular: List<EveyServerTitle>,
    val viewers: List<EveyServerViewer>,
    val recent: List<EveyServerPlay>,
    val load: EveyServerLoad?,
)

/** A number Evey may send as text. */
private fun JsonObject.amount(name: String): Double =
    (this[name] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull() ?: 0.0

data class EveyGenre(val name: String, val watchMs: Long, val percent: Int)

data class EveyMonth(val month: java.time.YearMonth, val watchMs: Long)

data class EveyPlayed(val name: String, val plays: Int, val watchMs: Long)

/** The signed-in profile's own figures, the ones Evey's /profile/stats page shows. */
data class EveyMyStats(
    val watchMs: Long,
    val plays: Int,
    val titles: Int,
    val genres: List<EveyGenre>,
    /** The last twelve months, oldest first, quiet ones included. */
    val months: List<EveyMonth>,
    val mostPlayed: List<EveyPlayed>,
) {
    val favouriteGenre: String get() = genres.firstOrNull()?.name ?: "-"
}

suspend fun EveyLibrary.myStats(): EveyMyStats {
    val profile = api.profileId ?: throw app.zelefin.core.ZelefinException.missingUser()
    val raw = api.get("/api/v1/activity/stats/user/$profile")
    val byMonth = raw.objects("byMonth").associateBy { it.amount("year").toInt() to it.amount("month").toInt() }
    val thisMonth = java.time.YearMonth.now()
    return EveyMyStats(
        watchMs = raw.amount("totalWatchTimeMs").toLong(),
        plays = raw.amount("totalPlays").toInt(),
        titles = raw.amount("uniqueItemsWatched").toInt(),
        genres = raw.objects("genres").sortedWith(compareByDescending<JsonObject> { it.amount("totalTimeMs") }.thenBy { it.str("genre").orEmpty() }).take(8).mapNotNull { genre ->
            genre.str("genre")?.let { EveyGenre(it, genre.amount("totalTimeMs").toLong(), Math.round(genre.amount("percent")).toInt()) }
        },
        months = (11 downTo 0).map { back ->
            val month = thisMonth.minusMonths(back.toLong())
            EveyMonth(month, byMonth[month.year to month.monthValue]?.amount("totalTimeMs")?.toLong() ?: 0L)
        },
        mostPlayed = raw.objects("mostPlayed").map {
            EveyPlayed(it.str("title") ?: "Unknown", it.amount("playCount").toInt(), it.amount("totalTimeMs").toLong())
        },
    )
}

suspend fun EveyLibrary.isServerAdmin(): Boolean = try {
    api.get("/api/v1/users/me").bool("isAdmin") == true
} catch (e: CancellationException) {
    throw e
} catch (e: Exception) {
    false
}

suspend fun EveyLibrary.serverStats(): EveyServerStats {
    val totals = api.get("/api/v1/activity/stats/server")
    // The totals are the page; a missing history or load reading only leaves its card out.
    val history = runCatching { api.get("/api/v1/activity/history").objects("entries") }.getOrDefault(emptyList())
    val reading = runCatching { api.get("/api/v1/activity/metrics").objects("metrics").lastOrNull() }.getOrNull()
    return EveyServerStats(
        plays = totals.amount("totalPlays").toInt(),
        watchMs = totals.amount("totalPlayTimeMs").toLong(),
        users = totals.amount("totalUsers").toInt(),
        titles = totals.amount("totalMediaItems").toInt(),
        librarySize = totals.amount("totalStorageBytes").toLong(),
        popular = totals.objects("popularMedia").take(10).map {
            EveyServerTitle(it.str("title") ?: "Untitled", it.amount("playCount").toInt(), it.amount("uniqueViewers").toInt())
        },
        viewers = totals.objects("activeUsers").take(10).map {
            EveyServerViewer(it.str("username") ?: "User", it.amount("playCount").toInt(), it.amount("totalWatchTimeMs").toLong())
        },
        recent = history.take(20).map { raw ->
            val user = raw.str("username") ?: "User"
            val profile = raw.str("profileName")?.takeIf { it.isNotEmpty() && it != user }
            EveyServerPlay(
                title = raw.str("mediaTitle") ?: "Untitled",
                user = if (profile == null) user else "$user ($profile)",
                device = listOfNotNull(raw.str("clientName"), raw.str("deviceName")).filter { it.isNotEmpty() }.joinToString(" · "),
                startedAt = raw.str("startedAt")?.let { runCatching { Instant.parse(it).toEpochMilli() }.getOrNull() },
            )
        },
        load = reading?.let {
            EveyServerLoad(
                streams = it.amount("activeStreams").toInt(),
                transcodes = it.amount("activeTranscodes").toInt(),
                cpu = it.amount("cpuPercent"),
                memory = it.amount("memoryPercent"),
                networkIn = it.amount("networkRxBps").toLong(),
                networkOut = it.amount("networkTxBps").toLong(),
                diskRead = it.amount("diskReadBps").toLong(),
                diskWrite = it.amount("diskWriteBps").toLong(),
                storageUsed = it.amount("storageUsedBytes").toLong(),
                storageTotal = it.amount("storageTotalBytes").toLong(),
            )
        },
    )
}

package app.zelefin.client.evey

import android.content.Context
import app.zelefin.client.push.NotificationPreferences
import app.zelefin.client.push.ZelefinPush
import app.zelefin.core.int
import app.zelefin.core.objects
import app.zelefin.core.str
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Evey has no mobile push (its push is browser-only), so Zelefin asks the server for what is new while the app
// is open and shows each entry as a local notification (iOS `EveyAlertMonitor`). Administrators also hear about
// server notices and about someone starting a title.

/** How much of one kind of new title a profile hears about, as Evey stores it. */
enum class EveyNotificationLevel(val wire: String, val label: String) {
    All("NOTIFICATION_LEVEL_ALL", "All"),
    Relevant("NOTIFICATION_LEVEL_RELEVANT", "Relevant"),
    Important("NOTIFICATION_LEVEL_HIGHLY_RELEVANT", "Important only"),
    Off("NOTIFICATION_LEVEL_DISABLED", "Off");

    fun next(): EveyNotificationLevel = entries[(ordinal + 1) % entries.size]

    companion object {
        fun parse(raw: String?): EveyNotificationLevel = entries.firstOrNull { it.wire == raw } ?: All
    }
}

data class EveyNotificationSettings(
    val movies: EveyNotificationLevel = EveyNotificationLevel.All,
    val series: EveyNotificationLevel = EveyNotificationLevel.All,
    val music: EveyNotificationLevel = EveyNotificationLevel.All,
)

private data class EveyAlertText(val title: String, val body: String, val itemId: String?, val key: String)

suspend fun EveyLibrary.notificationSettings(): EveyNotificationSettings {
    val raw = api.get("/api/v1/notifications/settings", listOf("profileId" to profileId.ifBlank { null }))
    return EveyNotificationSettings(
        EveyNotificationLevel.parse(raw.str("movieLevel")),
        EveyNotificationLevel.parse(raw.str("seriesLevel")),
        EveyNotificationLevel.parse(raw.str("musicLevel")),
    )
}

suspend fun EveyLibrary.updateNotificationSettings(settings: EveyNotificationSettings) {
    val body = buildJsonObject {
        put("profileId", profileId)
        put("movieLevel", settings.movies.wire)
        put("seriesLevel", settings.series.wire)
        put("musicLevel", settings.music.wire)
    }
    val reply = api.send("PUT", "/api/v1/notifications/settings", json = body.toString())
    if (!reply.ok) throw app.zelefin.core.ZelefinException.server("Evey didn't save the notification levels.")
}

/** Polls Evey while the app is in the foreground and posts what is new. */
class EveyAlertMonitor(private val context: Context, private val library: EveyLibrary, private val accountId: String) {
    private val prefs = context.getSharedPreferences("zelefin.evey.alerts", Context.MODE_PRIVATE)

    suspend fun run() {
        while (currentCoroutineContext().isActive) {
            if (NotificationPreferences.isAppForeground && ZelefinPush.isEnabled(context)) {
                try {
                    poll()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                }
            }
            delay(15_000)
        }
    }

    private suspend fun poll() {
        val alerts = mutableListOf<EveyAlertText>()
        // What push already tells this phone about is not shown a second time when the app is opened. The entries are
        // still marked seen, so turning push off later does not replay them.
        val pushed = EveyPush.saved(context, accountId)?.categoryIds.orEmpty().toSet()
        val newUser = fresh("user", library.api.get("/api/v1/notifications", listOf("profileId" to library.profileId.ifBlank { null }, "unreadOnly" to "true", "limit" to "50")).objects("notifications"))
        if (!pushed.containsAll(listOf("library", "requests"))) newUser.forEach { alerts += describe(it, admin = false) }

        if (library.isServerAdmin()) {
            if (adminAlertsOn(context)) {
                val newAdmin = fresh("admin", library.api.get("/api/v1/admin/notifications", listOf("unreadOnly" to "true", "limit" to "30")).objects("notifications"))
                if (!pushed.containsAll(listOf("adminRequests", "server"))) newAdmin.forEach { alerts += describe(it, admin = true) }
            }
            if (streamAlertsOn(context)) {
                val streams = streamAlerts()
                if ("playback" !in pushed) alerts += streams
            }
        }
        if (alerts.isEmpty()) return
        alerts.take(5).forEach { show(it) }
        if (alerts.size > 5) show(EveyAlertText("And more", "${alerts.size - 5} more updates on your server.", null, "more-${System.currentTimeMillis()}"))
    }

    private suspend fun streamAlerts(): List<EveyAlertText> {
        val playing = library.playbackSessions().filter { it.nowPlayingName != null && !it.isPaused }
        val keys = playing.associateBy { "${it.id}|${it.nowPlaying?.id ?: it.nowPlayingName}" }
        val known = seen("streams")
        save("streams", keys.keys)
        if (known == null) return emptyList()
        val me = library.profileId
        return keys.filterKeys { it !in known }.values.mapNotNull { session ->
            if (session.userId != null && session.userId == me) return@mapNotNull null
            EveyAlertText(
                "Now playing",
                "${session.userName} started ${session.nowPlayingName}.",
                session.nowPlaying?.id,
                "stream-${session.id}-${session.nowPlaying?.id}",
            )
        }
    }

    /** Entries not shown before. The first pass on an account only records what is already unread. */
    private fun fresh(scope: String, entries: List<JsonObject>): List<JsonObject> {
        val ids = entries.mapNotNull { it.str("id") }.toSet()
        val known = seen(scope)
        val merged = (known.orEmpty() + ids).let { if (it.size > 600) ids else it }
        save(scope, merged)
        if (known == null) return emptyList()
        return entries.filter { it.str("id") !in known }.reversed()
    }

    private fun describe(raw: JsonObject, admin: Boolean): EveyAlertText {
        val kind = raw.str("type").orEmpty().lowercase()
        val titleRaw = raw.str("title").orEmpty()
        val name = raw.str("subject") ?: titleRaw.substringAfter(':', titleRaw).trim()
        val seasons = raw.int("seasonCount") ?: 0
        val episodes = raw.int("episodeCount") ?: 0
        val (heading, body) = when {
            "movie" in kind -> "New movie" to "$name was added to the library."
            "season" in kind -> "New season" to if (seasons > 1) "$name has $seasons new seasons." else "$name has a new season."
            "episode" in kind -> "New episodes" to if (episodes > 1) "$name has $episodes new episodes." else "$name has a new episode."
            "series" in kind || "show" in kind -> "New series" to "$name was added to the library."
            "album" in kind || "music" in kind -> "New album" to "$name was added to the library."
            else -> (if (admin) "Server notice" else "Evey") to (raw.str("message") ?: name.ifEmpty { titleRaw })
        }
        return EveyAlertText(heading, body, raw.str("mediaItemId"), "${if (admin) "admin" else "user"}-${raw.str("id")}")
    }

    private fun show(alert: EveyAlertText) {
        ZelefinPush.show(
            context,
            buildMap {
                put("local", "1")
                put("title", alert.title)
                put("body", alert.body)
                alert.itemId?.let { put("itemId", it) }
            },
            alert.title,
            alert.body,
            // The "mute while open" rule exists for server pushes landing on top of the app; these are made by it.
            applyPresentationRules = false,
        )
    }

    private fun key(scope: String) = "seen.$scope.$accountId"

    private fun seen(scope: String): Set<String>? = prefs.getStringSet(key(scope), null)

    private fun save(scope: String, ids: Set<String>) {
        prefs.edit().putStringSet(key(scope), HashSet(ids)).apply()
    }

    companion object {
        private const val ADMIN_KEY = "admin-alerts"
        private const val STREAM_KEY = "stream-alerts"

        fun adminAlertsOn(context: Context) = context.getSharedPreferences("zelefin.evey.alerts", Context.MODE_PRIVATE).getBoolean(ADMIN_KEY, true)
        fun streamAlertsOn(context: Context) = context.getSharedPreferences("zelefin.evey.alerts", Context.MODE_PRIVATE).getBoolean(STREAM_KEY, true)

        fun setAdminAlerts(context: Context, on: Boolean) =
            context.getSharedPreferences("zelefin.evey.alerts", Context.MODE_PRIVATE).edit().putBoolean(ADMIN_KEY, on).apply()

        fun setStreamAlerts(context: Context, on: Boolean) =
            context.getSharedPreferences("zelefin.evey.alerts", Context.MODE_PRIVATE).edit().putBoolean(STREAM_KEY, on).apply()
    }
}

package app.zelefin.client.evey

import app.zelefin.client.jellyfin.CollectionEditor
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.int
import app.zelefin.core.objects
import app.zelefin.core.str
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Evey's collections and playlists. Neither is a media item on the server, so the app's "folder"
// items are made here (iOS `EveyShelves`).

private val knownCollections = ConcurrentHashMap<String, MediaItem>()

private fun collectionKey(api: EveyApi, id: String) = "${api.baseUrl}|$id"

/** A collection seen earlier in a list, so its page can be opened by id. */
fun EveyLibrary.knownCollection(id: String): MediaItem? = knownCollections[collectionKey(api, id)]

suspend fun EveyLibrary.allCollections(): List<MediaItem> =
    api.get("/api/v1/collections").objects("collections").mapNotNull { raw ->
        val id = raw.str("id") ?: return@mapNotNull null
        MediaItem(
            id = id,
            name = raw.str("name").orEmpty(),
            kind = MediaKind.Collection,
            overview = raw.str("overview"),
            posterUrl = raw.str("posterUrl"),
            backdropUrl = raw.str("backdropUrl") ?: raw.str("posterUrl"),
        ).also { knownCollections[collectionKey(api, id)] = it }
    }

suspend fun EveyLibrary.collectionMembers(id: String): List<MediaItem> {
    val ids = api.get("/api/v1/collections/$id/items").strings("mediaItemIds")
    return itemsFor(ids)
}

private fun JsonObject.strings(name: String): List<String> =
    (this[name] as? kotlinx.serialization.json.JsonArray)
        ?.mapNotNull { (it as? kotlinx.serialization.json.JsonPrimitive)?.content }
        .orEmpty()

/** Full items for a list of ids, in the same order. A few at a time, so a long list stays polite. */
private suspend fun EveyLibrary.itemsFor(ids: List<String>): List<MediaItem> = coroutineScope {
    val raw = ids.chunked(8).flatMap { chunk ->
        chunk.map { id -> async { runCatching { api.get("/api/v1/media/$id") }.getOrNull() } }.awaitAll().filterNotNull()
    }
    mapAll(raw)
}

/** Ids of playlists start with this; collections and media don't. */
private const val PlaylistPrefix = "pl-"

fun isEveyPlaylist(id: String): Boolean = id.startsWith(PlaylistPrefix)

suspend fun EveyLibrary.playlists(): List<MediaItem> =
    api.get("/api/v1/playlists").objects("playlists").mapNotNull { raw ->
        val id = raw.str("id") ?: return@mapNotNull null
        MediaItem(id = id, name = raw.str("name") ?: "Playlist", kind = MediaKind.Playlist, overview = raw.str("description"))
    }

private suspend fun EveyLibrary.playlistMediaIds(playlistId: String): List<String> =
    api.get("/api/v1/playlists/$playlistId/items").objects("items").mapNotNull { it.str("mediaItemId") }

suspend fun EveyLibrary.playlistItems(playlistId: String): List<MediaItem> = itemsFor(playlistMediaIds(playlistId))

/** The playlists a title can be added to, and the ones that already hold it. */
suspend fun EveyLibrary.playlistEditor(itemId: String): CollectionEditor = coroutineScope {
    // Smart playlists fill themselves and can't be edited by hand.
    val editable = api.get("/api/v1/playlists").objects("playlists")
        .filter { it.str("type") != "PLAYLIST_TYPE_SMART" && it.int("type") != 2 }
        .mapNotNull { raw ->
            val id = raw.str("id") ?: return@mapNotNull null
            MediaItem(id = id, name = raw.str("name") ?: "Playlist", kind = MediaKind.Playlist)
        }
    val holding = editable.map { playlist ->
        async { playlist.id.takeIf { itemId in runCatching { playlistMediaIds(playlist.id) }.getOrDefault(emptyList()) } }
    }.awaitAll().filterNotNull().toSet()
    CollectionEditor(editable, holding)
}

suspend fun EveyLibrary.createPlaylist(name: String, itemId: String) {
    val id = api.post("/api/v1/playlists", buildJsonObject { put("name", name) }).str("id")
        ?: throw ZelefinException.server("Evey didn't make the playlist.")
    setPlaylistMember(id, itemId, true)
}

suspend fun EveyLibrary.setPlaylistMember(playlistId: String, itemId: String, member: Boolean) {
    if (member) {
        api.post(
            "/api/v1/playlists/$playlistId/items",
            buildJsonObject {
                put("mediaItemId", itemId)
                put("mediaType", "video")
            },
        )
    } else {
        api.expect(api.send("DELETE", "/api/v1/playlists/$playlistId/items/$itemId"))
    }
}

// Watch hours: a kids profile locks on every device outside them.

data class EveyHours(val start: Int, val end: Int)

/** [days] count from Sunday as 0. */
data class EveyHoursRule(val days: List<Int>, val ranges: List<EveyHours>)

data class EveySchedule(val enabled: Boolean, val mode: String, val rules: List<EveyHoursRule>)

data class EveyScheduleState(val schedule: EveySchedule, val isOpen: Boolean, val timezone: String)

private fun schedule(raw: JsonObject): EveySchedule = EveySchedule(
    enabled = raw.bool("enabled") == true,
    mode = raw.str("mode") ?: "week",
    rules = raw.objects("rules").map { rule ->
        EveyHoursRule(
            days = rule.strings("days").mapNotNull { it.toIntOrNull() },
            ranges = rule.objects("ranges").mapNotNull { range ->
                val start = range.int("start") ?: return@mapNotNull null
                EveyHours(start, range.int("end") ?: return@mapNotNull null)
            },
        )
    },
)

suspend fun EveyLibrary.kidsProfiles(): List<EveyProfile> {
    val userId = api.get("/api/v1/users/me").str("id") ?: return emptyList()
    return api.get("/api/v1/users/$userId/profiles").objects("profiles")
        .filter { it.bool("isKids") == true }
        .mapNotNull { raw ->
            val id = raw.str("id") ?: return@mapNotNull null
            EveyProfile(id, raw.str("name") ?: "Profile", null, hasPin = false, isKids = true, isDefault = false)
        }
}

suspend fun EveyLibrary.scheduleState(profileId: String): EveyScheduleState {
    val raw = api.get("/api/v1/profiles/$profileId/schedule")
    val saved = raw["schedule"] as? JsonObject
    val proposal = raw["proposal"] as? JsonObject
    // A suggestion isn't in force until it is saved.
    val shown = saved?.let(::schedule)
        ?: proposal?.let { schedule(it).copy(enabled = false) }
        ?: EveySchedule(false, "week", emptyList())
    val access = raw["access"] as? JsonObject
    return EveyScheduleState(shown, access?.bool("open") != false, raw.str("timezone").orEmpty())
}

suspend fun EveyLibrary.saveSchedule(profileId: String, value: EveySchedule) {
    val body = buildJsonObject {
        put(
            "schedule",
            buildJsonObject {
                put("enabled", value.enabled)
                put("mode", value.mode)
                put(
                    "rules",
                    kotlinx.serialization.json.JsonArray(
                        value.rules.map { rule ->
                            buildJsonObject {
                                put("days", kotlinx.serialization.json.JsonArray(rule.days.map { kotlinx.serialization.json.JsonPrimitive(it) }))
                                put(
                                    "ranges",
                                    kotlinx.serialization.json.JsonArray(
                                        rule.ranges.map { range ->
                                            buildJsonObject {
                                                put("start", range.start)
                                                put("end", range.end)
                                            }
                                        },
                                    ),
                                )
                            }
                        },
                    ),
                )
            },
        )
    }
    api.expect(api.send("PUT", "/api/v1/profiles/$profileId/schedule", json = body.toString()))
}

/** Opens a locked profile with the parental PIN. */
suspend fun EveyLibrary.unlockSchedule(profileId: String, pin: String) {
    api.post("/api/v1/profiles/$profileId/schedule/unlock", buildJsonObject { put("pin", pin) })
}

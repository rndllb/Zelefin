package app.zelefin.client.evey

import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.int
import app.zelefin.core.objects
import app.zelefin.core.str
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// The Switcher plugin brings watch history over from a Jellyfin or Plex server (iOS `EveySwitcher.swift`). Its page is
// Evey's own, so these are Evey's routes: the servers granted to the plugin, who each of their users becomes, a
// preview, then the import.

data class EveySource(val id: String, val name: String, val address: String)

/** What Evey found at an address, confirmed by the administrator before anything is stored. */
data class EveySourceProbe(val resolvedIp: String, val plainHttp: Boolean, val certSha256: String, val certSubject: String)

data class EveySourceUser(val id: String, val name: String, val suggestedProfileId: String)

/** An Evey profile a source user can become. */
data class EveyImportTarget(val userId: String, val profileId: String, val name: String)

/** Things beyond watch history, each copied only when the administrator ticks it. */
enum class EveyImportExtra(val wire: String, val title: String) {
    Favorites("favorites", "Favorites"),
    Ratings("ratings", "Likes and Dislikes"),
    Playlists("playlists", "Playlists"),
    Languages("languages", "Language Settings"),
    Avatar("avatar", "Profile Picture"),
    Parental("parental", "Age Limit and Blocked Tags"),
    LibraryAccess("libraryAccess", "Library Access"),
}

data class EveyImportStatus(val phase: String, val busy: Boolean, val progress: String, val errors: List<String>, val applied: List<Pair<String, String>>)

data class EveyImportUser(val id: String, val heading: String, val changes: String, val found: String, val extras: List<EveyImportExtra>)

data class EveyImportPreview(val id: String, val users: List<EveyImportUser>, val errors: List<String>)

private fun pluginPath(plugin: String) = "/api/v1/admin/plugins/$plugin"
private fun importPath(plugin: String, source: String) = "${pluginPath(plugin)}/history-import/$source"

private suspend fun EveyLibrary.act(method: String, path: String, body: JsonObject = JsonObject(emptyMap())) {
    val reply = api.send(method, path, json = body.toString())
    if (!reply.ok) throw ZelefinException.server(reply.json().str("message") ?: "Evey answered HTTP ${reply.status}.")
}

private fun strings(raw: JsonObject, name: String): List<String> =
    (raw[name] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty()

private fun counts(raw: JsonObject, vararg parts: Pair<String, String>): String =
    parts.mapNotNull { (key, word) -> raw.int(key)?.takeIf { it > 0 }?.let { "$it $word" } }.joinToString(" · ").ifEmpty { "Nothing new" }

suspend fun EveyLibrary.importSources(pluginId: String): List<EveySource> =
    api.get("${pluginPath(pluginId)}/lan-destinations").objects("destinations").mapNotNull { raw ->
        if (raw.bool("granted") != true) return@mapNotNull null
        val id = raw.str("sourceId") ?: return@mapNotNull null
        val host = raw.str("host").orEmpty()
        val port = raw.int("port")?.let { ":$it" }.orEmpty()
        EveySource(id, raw.str("label")?.takeIf { it.isNotEmpty() } ?: host, "${raw.str("scheme") ?: "http"}://$host$port${raw.str("basePath").orEmpty()}")
    }

suspend fun EveyLibrary.probeSource(pluginId: String, url: String): EveySourceProbe {
    val raw = api.post("${pluginPath(pluginId)}/lan-destinations/probe", buildJsonObject { put("url", url) })
    if (raw.bool("reachable") != true) throw ZelefinException.server(raw.str("error") ?: "Evey couldn't reach that address.")
    return EveySourceProbe(raw.str("resolvedIp").orEmpty(), raw.bool("plainHttp") == true, raw.str("certSha256").orEmpty(), raw.str("certSubject").orEmpty())
}

/** Lets the plugin reach a server. Evey keeps the key and adds it to the calls itself. */
suspend fun EveyLibrary.addSource(pluginId: String, label: String, plex: Boolean, url: String, key: String, probe: EveySourceProbe) = act(
    "POST",
    "${pluginPath(pluginId)}/lan-destinations",
    buildJsonObject {
        put("label", label)
        put("serverKind", if (plex) "plex" else "jellyfin")
        put("url", url)
        put("injectMode", if (plex) "query" else "header")
        put("injectName", if (plex) "X-Plex-Token" else "Authorization")
        put("injectValueTemplate", if (plex) "{key}" else "MediaBrowser Token=\"{key}\"")
        put("secret", key)
        put("confirmedIp", probe.resolvedIp)
        put("confirmedCertSha256", if (probe.plainHttp) "" else probe.certSha256)
    },
)

suspend fun EveyLibrary.removeSource(pluginId: String, sourceId: String) =
    act("PUT", "${pluginPath(pluginId)}/lan-destinations/$sourceId", buildJsonObject { put("revoke", true) })

suspend fun EveyLibrary.sourceUsers(pluginId: String, sourceId: String): List<EveySourceUser> =
    api.get("${importPath(pluginId, sourceId)}/source-users").objects("users").mapNotNull { raw ->
        val id = raw.str("id") ?: return@mapNotNull null
        EveySourceUser(id, raw.str("name") ?: id, raw.str("suggestedProfileId").orEmpty())
    }

suspend fun EveyLibrary.importTargets(): List<EveyImportTarget> {
    val users = api.get("/api/v1/users").objects("users").associate { it.str("id").orEmpty() to (it.str("username") ?: "User") }
    return api.get("/api/v1/admin/profiles").objects("profiles").mapNotNull { raw ->
        val profile = raw.str("id") ?: return@mapNotNull null
        val user = raw.str("userId") ?: return@mapNotNull null
        val account = users[user] ?: return@mapNotNull null
        val name = raw.str("name") ?: account
        EveyImportTarget(user, profile, if (name == account) name else "$account · $name")
    }
}

/** Source user to Evey profile, as saved. */
suspend fun EveyLibrary.importMapping(pluginId: String, sourceId: String): Map<String, String> =
    api.get("${importPath(pluginId, sourceId)}/mapping").objects("entries")
        .associate { it.str("sourceUserId").orEmpty() to it.str("profileId").orEmpty() }

/** Saves who is who, then has Evey work out what an import would change. Nothing is written. */
suspend fun EveyLibrary.previewImport(pluginId: String, sourceId: String, mapping: List<Pair<EveySourceUser, EveyImportTarget>>) {
    act(
        "PUT",
        "${importPath(pluginId, sourceId)}/mapping",
        buildJsonObject {
            put("entries", buildJsonArray {
                mapping.forEach { (user, target) ->
                    add(buildJsonObject {
                        put("sourceUserId", user.id)
                        put("sourceUserName", user.name)
                        put("userId", target.userId)
                        put("profileId", target.profileId)
                    })
                }
            })
        },
    )
    act("POST", "${importPath(pluginId, sourceId)}/preview")
}

suspend fun EveyLibrary.importStatus(pluginId: String, sourceId: String): EveyImportStatus {
    val raw = api.get("${importPath(pluginId, sourceId)}/status")
    val phase = raw.str("phase").orEmpty()
    val total = raw.int("usersTotal") ?: 0
    val verb = if (phase == "applying") "Importing" else "Comparing"
    return EveyImportStatus(
        phase = phase,
        busy = raw.bool("running") == true || phase == "previewing" || phase == "applying",
        progress = if (total > 0) "$verb ${raw.str("currentSourceUser").orEmpty()} (${raw.int("usersDone") ?: 0} of $total)" else "$verb…",
        errors = strings(raw, "errors"),
        applied = raw.objects("appliedUsers").map {
            "${it.str("sourceUserName").orEmpty()} → ${it.str("profileName").orEmpty()}" to counts(
                it, "newlyWatched" to "watched", "positionsNew" to "resume points", "positionsReplaced" to "replaced",
                "favoritesAdded" to "favorites", "ratingsSet" to "ratings", "playlistsCreated" to "playlists",
            )
        },
    )
}

suspend fun EveyLibrary.importPreview(pluginId: String, sourceId: String): EveyImportPreview? {
    val raw = api.get("${importPath(pluginId, sourceId)}/preview")
    if (raw.bool("ready") != true) return null
    val users = raw.objects("users").mapNotNull { user ->
        val id = user.str("sourceUserId") ?: return@mapNotNull null
        val extras = EveyImportExtra.entries.filter { extra ->
            when (extra) {
                EveyImportExtra.Favorites -> (user.int("favoritesNew") ?: 0) > 0
                EveyImportExtra.Ratings -> (user.int("ratingsNew") ?: 0) > 0
                EveyImportExtra.Playlists -> user.objects("playlists").any { it.bool("exists") != true || (it.int("itemsNew") ?: 0) > 0 }
                EveyImportExtra.Languages -> user.bool("languagesChange") == true
                EveyImportExtra.Avatar -> user.bool("avatarAvailable") == true
                EveyImportExtra.Parental -> user.bool("parentalChange") == true
                EveyImportExtra.LibraryAccess -> user.bool("libraryAccessChange") == true
            }
        }
        EveyImportUser(
            id = id,
            heading = "${user.str("sourceUserName").orEmpty()} → ${user.str("profileName").orEmpty()}",
            changes = counts(
                user, "newlyWatched" to "newly watched", "positionsNew" to "resume points",
                "positionsReplaced" to "resume points replaced", "playCountsRaised" to "play counts",
            ),
            found = "${user.int("matched") ?: 0} found, ${user.int("unmatched") ?: 0} not in your libraries",
            extras = extras,
        )
    }
    return EveyImportPreview(raw.str("previewId").orEmpty(), users, strings(raw, "errors"))
}

suspend fun EveyLibrary.applyImport(pluginId: String, sourceId: String, previewId: String, excluded: Set<String>, extras: Map<String, Set<EveyImportExtra>>) {
    val included = extras.filter { (user, picked) -> user !in excluded && picked.isNotEmpty() }
    act(
        "POST",
        "${importPath(pluginId, sourceId)}/apply",
        buildJsonObject {
            put("previewId", previewId)
            put("excludedSourceUserIds", JsonArray(excluded.sorted().map(::JsonPrimitive)))
            put("languageSourceUserIds", JsonArray(included.filter { EveyImportExtra.Languages in it.value }.keys.sorted().map(::JsonPrimitive)))
            put("choices", buildJsonArray {
                included.forEach { (user, picked) ->
                    val flags = picked - EveyImportExtra.Languages
                    if (flags.isNotEmpty()) add(buildJsonObject {
                        put("sourceUserId", user)
                        flags.forEach { put(it.wire, true) }
                    })
                }
            })
        },
    )
}

suspend fun EveyLibrary.discardImportPreview(pluginId: String, sourceId: String) =
    act("DELETE", "${importPath(pluginId, sourceId)}/preview")

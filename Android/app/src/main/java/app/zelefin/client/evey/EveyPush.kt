package app.zelefin.client.evey

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import app.zelefin.client.network.GatewayHttp
import app.zelefin.client.push.ZelefinPush
import app.zelefin.core.ZelefinException
import app.zelefin.core.objects
import app.zelefin.core.str
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

// Push while the app is closed (iOS `EveyPush.swift`). Evey cannot push to apps, so ONE webhook per server feeds
// Zelefin's push service, and the Zelefin plugin inside Evey vouches for each user's phone with a signed ticket.
// An administrator sets the webhook up once; everyone else only flips the switch.

data class EveyPushCategory(val id: String, val title: String, val detail: String, val adminOnly: Boolean, val events: List<String>) {
    companion object {
        val all = listOf(
            EveyPushCategory("library", "New Titles", "Movies, series and episodes added", false, listOf("media.item.added")),
            EveyPushCategory("requests", "Your Requests", "When a request is answered or ready", false, listOf("media.request.answered", "media.request.available")),
            EveyPushCategory("adminRequests", "New Requests", "When someone requests a title", true, listOf("media.request.created")),
            EveyPushCategory("playback", "Someone Starts Watching", "When another profile starts a title", true, listOf("playback.started")),
            EveyPushCategory("server", "Server Problems", "Failed backups, plugin errors, transcode failures", true, listOf("backup.failed", "plugin.error", "library.prune.suspended", "transcode.failed", "transcoding.derived_cache_full")),
        )
        val defaultIds = setOf("library", "requests")
    }
}

data class EveyPushRegistration(
    val channelId: String,
    val deviceId: String,
    /** Proves this phone owns its membership. Only ever sent to the push service. */
    val manageKey: String,
    val token: String,
    val categoryIds: List<String>,
    /** What Evey vouched for when the phone last joined; the push service enforces it. */
    val admin: Boolean,
    val joinedAt: Long,
)

/** The webhook an administrator pastes into Evey, once for the whole server. */
data class EveyWebhookInfo(val url: String, val secret: String, val verified: Boolean)

object EveyPush {
    private const val BASE = "https://push.zelefin.app"
    const val PLUGIN_URL = "https://github.com/rndllb/zelefin-companion-for-evey"
    private const val RENEW_AFTER_MS = 3L * 24 * 3600 * 1000
    private val jsonType = "application/json".toMediaType()

    private fun prefs(context: Context): SharedPreferences = try {
        val key = MasterKey.Builder(context).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
        EncryptedSharedPreferences.create(
            context, "zelefin.evey.push", key,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    } catch (_: Exception) {
        context.getSharedPreferences("zelefin.evey.push.fallback", Context.MODE_PRIVATE)
    }

    fun saved(context: Context, accountId: String): EveyPushRegistration? {
        val text = prefs(context).getString(accountId, null) ?: return null
        val json = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return null
        return EveyPushRegistration(
            channelId = json.str("channelId") ?: return null,
            deviceId = json.str("deviceId") ?: return null,
            manageKey = json.str("manageKey") ?: return null,
            token = json.str("token") ?: return null,
            categoryIds = (json["categoryIds"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty(),
            admin = (json["admin"] as? JsonPrimitive)?.booleanOrNull == true,
            joinedAt = (json["joinedAt"] as? JsonPrimitive)?.longOrNull ?: 0L,
        )
    }

    private fun save(context: Context, accountId: String, registration: EveyPushRegistration?) {
        val editor = prefs(context).edit()
        if (registration == null) {
            editor.remove(accountId)
        } else {
            editor.putString(
                accountId,
                buildJsonObject {
                    put("channelId", registration.channelId)
                    put("deviceId", registration.deviceId)
                    put("manageKey", registration.manageKey)
                    put("token", registration.token)
                    put("categoryIds", buildJsonArray { registration.categoryIds.forEach { add(JsonPrimitive(it)) } })
                    put("admin", registration.admin)
                    put("joinedAt", registration.joinedAt)
                }.toString(),
            )
        }
        editor.apply()
    }

    private class Surface(val channelId: String?, val ticket: String?)

    /** The plugin draws a small native document; its `zelefin.*` pairs are for the app, the rest is for people. */
    private suspend fun surface(library: EveyLibrary, pluginId: String, admin: Boolean): Surface {
        val slot = if (admin) "admin.plugin.config" else "settings.user.appearance"
        val document = library.api.get("/api/v1/plugins/$pluginId/sdui/$slot", listOf("surface" to "mobile", "version" to "1"))
        val found = mutableMapOf<String, String>()
        fun walk(element: JsonElement) {
            when (element) {
                is JsonObject -> {
                    val key = element.str("k")
                    if (key != null && key.startsWith("zelefin.")) element.str("v")?.let { found[key] = it }
                    element.values.forEach(::walk)
                }
                is JsonArray -> element.forEach(::walk)
                else -> Unit
            }
        }
        walk(document)
        return Surface(found["zelefin.channel"], found["zelefin.ticket"])
    }

    private class Context2(val library: EveyLibrary, val pluginId: String, val admin: Boolean)

    private suspend fun context(library: EveyLibrary): Context2 {
        val plugins = library.installedPlugins()
        val pluginId = plugins.pushId ?: throw ZelefinException.server(
            if (plugins.isAdmin) "Install the Zelefin plugin in Evey first: Admin → Plugins → Install Plugin → From URL → $PLUGIN_URL"
            else "Your Evey administrator needs to install the Zelefin plugin before alerts can reach this phone.",
        )
        return Context2(library, pluginId, plugins.isAdmin)
    }

    /** A fresh ticket for this user. The first administrator to get here sets the server up: one channel, one webhook. */
    private suspend fun ticket(c: Context2): Surface {
        var surface = surface(c.library, c.pluginId, c.admin)
        if (surface.channelId == null) {
            if (!c.admin) throw ZelefinException.server("Your Evey administrator hasn't turned on server alerts yet. Ask them to open Zelefin → Settings → Notifications.")
            val created = send("POST", "/evey/v2/channels", null, "{}")?.let { runCatching { Json.parseToJsonElement(it) as? JsonObject }.getOrNull() }
            val channelId = created?.str("channelId")
            val ticketKey = created?.str("ticketKey")
            if (channelId == null || ticketKey == null) throw ZelefinException.server("Zelefin's push service did not answer. Try again in a moment.")
            val config = buildJsonObject { put("values", buildJsonObject { put("channel_id", channelId); put("ticket_key", ticketKey) }) }
            val reply = c.library.api.send("PUT", "/api/v1/admin/plugins/${c.pluginId}/config", emptyList(), config.toString())
            if (!reply.ok) throw ZelefinException.server("Evey didn't accept the plugin settings.")
            surface = surface(c.library, c.pluginId, true)
        }
        if (surface.channelId == null || surface.ticket == null) {
            throw ZelefinException.server("Your Evey administrator hasn't turned on server alerts yet. Ask them to open Zelefin → Settings → Notifications.")
        }
        return surface
    }

    private suspend fun join(context: Context, library: EveyLibrary, accountId: String, token: String, ids: List<String>, name: String): EveyPushRegistration {
        val c = context(library)
        val surface = ticket(c)
        val body = buildJsonObject {
            put("platform", "android")
            put("token", token)
            put("ticket", surface.ticket!!)
            put("name", name)
            put("categories", buildJsonArray { ids.forEach { add(JsonPrimitive(it)) } })
        }
        val reply = send("POST", "/evey/v2/channels/${surface.channelId}/devices", null, body.toString())
            ?: throw ZelefinException.server("Zelefin's push service could not save this phone. Try again in a moment.")
        val json = runCatching { Json.parseToJsonElement(reply) as? JsonObject }.getOrNull()
        val registration = EveyPushRegistration(
            channelId = surface.channelId!!,
            deviceId = json?.str("deviceId") ?: throw ZelefinException.server("Zelefin's push service did not answer. Try again in a moment."),
            manageKey = json.str("manageKey").orEmpty(),
            token = token,
            categoryIds = (json["categories"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: ids,
            admin = (json["admin"] as? JsonPrimitive)?.booleanOrNull == true,
            joinedAt = System.currentTimeMillis(),
        )
        if (registration.manageKey.isEmpty()) throw ZelefinException.server("Zelefin's push service did not answer. Try again in a moment.")
        save(context, accountId, registration)
        if (registration.admin) syncProfileNames(context, library, accountId, force = true)
        return registration
    }

    /** Joins the server's push channel, or updates the categories when already joined. */
    suspend fun enable(context: Context, library: EveyLibrary, accountId: String, categories: Set<String>, name: String = ""): EveyPushRegistration {
        val token = ZelefinPush.fetchToken(context)
            ?: throw ZelefinException.server("This phone has no push token yet. Allow notifications, then try again.")
        val ids = EveyPushCategory.all.map { it.id }.filter { it in categories }
        saved(context, accountId)?.let { current ->
            val stale = System.currentTimeMillis() - current.joinedAt > RENEW_AFTER_MS
            if (!stale) {
                if (current.token == token && current.categoryIds == ids) return current
                if (update(current, token, ids)) {
                    return current.copy(token = token, categoryIds = ids).also { save(context, accountId, it) }
                }
            }
        }
        return join(context, library, accountId, token, ids, name)
    }

    /** Proves this phone again when due, so a user Evey removed, or an administrator it demoted, stops getting alerts within days. */
    suspend fun renewIfDue(context: Context, library: EveyLibrary, accountId: String) {
        val current = saved(context, accountId) ?: return
        if (System.currentTimeMillis() - current.joinedAt <= RENEW_AFTER_MS) return
        runCatching { enable(context, library, accountId, current.categoryIds.toSet()) }
            .onFailure { if (it is kotlin.coroutines.cancellation.CancellationException) throw it }
    }

    /** The webhook address and secret, for an administrator only. */
    suspend fun webhookInfo(library: EveyLibrary): EveyWebhookInfo {
        val c = context(library)
        if (!c.admin) throw ZelefinException.server("Only an Evey administrator can see the webhook.")
        val surface = ticket(c)
        val body = buildJsonObject { put("ticket", surface.ticket!!) }
        val reply = send("POST", "/evey/v2/channels/${surface.channelId}/info", null, body.toString())
            ?: throw ZelefinException.server("Zelefin's push service did not answer. Try again in a moment.")
        val json = runCatching { Json.parseToJsonElement(reply) as? JsonObject }.getOrNull()
        return EveyWebhookInfo(
            url = json?.str("url") ?: throw ZelefinException.server("Zelefin's push service did not answer. Try again in a moment."),
            secret = json.str("hookSecret").orEmpty(),
            verified = (json["verified"] as? JsonPrimitive)?.booleanOrNull == true,
        )
    }

    /** Administrators only, at most hourly: sends the names of the server's profiles to the push service. */
    suspend fun syncProfileNames(context: Context, library: EveyLibrary, accountId: String, force: Boolean = false) {
        if (saved(context, accountId)?.admin != true) return
        val prefs = prefs(context)
        val key = "names.$accountId"
        if (!force && System.currentTimeMillis() - prefs.getLong(key, 0L) < 3_600_000L) return
        try {
            val c = context(library)
            if (!c.admin) return
            val surface = ticket(c)
            val names = buildJsonObject {
                library.api.get("/api/v1/admin/profiles").objects("profiles").forEach { profile ->
                    val id = profile.str("id")
                    val name = profile.str("name")
                    if (id != null && !name.isNullOrEmpty()) put(id, name)
                }
            }
            if (names.isEmpty()) return
            val body = buildJsonObject { put("ticket", surface.ticket ?: return); put("names", names) }
            send("POST", "/evey/v2/channels/${surface.channelId}/profiles", null, body.toString())
            prefs.edit().putLong(key, System.currentTimeMillis()).apply()
        } catch (e: kotlin.coroutines.cancellation.CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }

    private fun device(r: EveyPushRegistration) = "/evey/v2/channels/${r.channelId}/devices/${r.deviceId}"

    suspend fun disable(context: Context, accountId: String) {
        saved(context, accountId)?.let { send("DELETE", device(it), it.manageKey, null) }
        save(context, accountId, null)
    }

    /** A new Firebase token goes to the push service under the same membership. */
    suspend fun refreshToken(context: Context, library: EveyLibrary, accountId: String, token: String) {
        val current = saved(context, accountId) ?: return
        if (current.token == token) return
        if (update(current, token, null)) {
            save(context, accountId, current.copy(token = token))
        } else {
            runCatching { enable(context, library, accountId, current.categoryIds.toSet()) }
                .onFailure { if (it is kotlin.coroutines.cancellation.CancellationException) throw it }
        }
    }

    /** Asks the push service to send this phone a test alert. True when it accepted the request. */
    suspend fun sendTest(registration: EveyPushRegistration): Boolean =
        send("POST", "${device(registration)}/test", registration.manageKey, "{}") != null

    /** True once Evey has delivered something that passed the signature check. Null when the push service can't say. */
    suspend fun connected(registration: EveyPushRegistration): Boolean? {
        val reply = send("GET", device(registration), registration.manageKey, null) ?: return null
        val json = runCatching { Json.parseToJsonElement(reply) as? JsonObject }.getOrNull() ?: return null
        return (json["verified"] as? JsonPrimitive)?.booleanOrNull
    }

    private suspend fun update(registration: EveyPushRegistration, token: String?, categories: List<String>?): Boolean {
        val body = buildJsonObject {
            token?.let { put("token", it) }
            categories?.let { list -> put("categories", buildJsonArray { list.forEach { add(JsonPrimitive(it)) } }) }
        }
        return send("PUT", device(registration), registration.manageKey, body.toString()) != null
    }

    private suspend fun send(method: String, path: String, manageKey: String?, json: String?): String? = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url("$BASE$path")
            .method(method, json?.toRequestBody(jsonType) ?: if (method == "GET" || method == "DELETE") null else "".toRequestBody(jsonType))
            .apply { manageKey?.let { header("Authorization", "Bearer $it") } }
            .build()
        runCatching {
            GatewayHttp.client.newCall(request).execute().use { response ->
                if (response.isSuccessful) response.body?.string().orEmpty() else null
            }
        }.getOrNull()
    }
}

suspend fun EveyLibrary.accountUserId(): String? = try {
    api.get("/api/v1/users/me").str("id")
} catch (e: kotlin.coroutines.cancellation.CancellationException) {
    throw e
} catch (_: Exception) {
    null
}

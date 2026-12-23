package app.zelefin.client.evey

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import app.zelefin.client.ZelefinLog
import app.zelefin.client.network.GatewayHttp
import app.zelefin.client.push.ZelefinPush
import app.zelefin.core.str
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Request

// Push while the app is closed, over Evey's own Web Push (Evey 0.1.24 and later; iOS `EveyPush.swift`). The phone
// registers an address at push.zelefin.app with its server at sign-in; Evey sends it the profile's notifications,
// encrypted to this phone, and the relay passes them to Firebase. There is nothing for an administrator to set up.
object EveyPush {
    private const val BASE = "https://push.zelefin.app"
    private const val KEYS = "webpush.keys"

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

    private fun endpointKey(accountId: String) = "webpush.$accountId"

    /** The saved keys, or null when this phone never registered. */
    fun keys(context: Context): WebPushKeys? = prefs(context).getString(KEYS, null)?.let(WebPushKeys::parse)

    private fun savedOrNewKeys(context: Context): WebPushKeys = keys(context)
        ?: WebPushKeys.create().also { prefs(context).edit().putString(KEYS, it.serialized()).apply() }

    /** True when the server has this phone's address for the account. */
    fun registered(context: Context, accountId: String): Boolean = prefs(context).contains(endpointKey(accountId))

    /**
     * Registers this phone for the signed-in profile, or removes it when notifications are off. Safe to repeat:
     * registering an address again replaces it, which is also how a profile switch moves it.
     */
    suspend fun sync(context: Context, library: EveyLibrary, accountId: String) {
        removeLegacy(context, accountId)
        if (!ZelefinPush.isEnabled(context)) return remove(context, library, accountId)
        val token = ZelefinPush.fetchToken(context) ?: return
        val keys = savedOrNewKeys(context)
        val endpoint = "$BASE/wp/fcm/$token"
        val body = buildJsonObject {
            put("endpoint", endpoint)
            put("keys", buildJsonObject { put("p256dh", keys.p256dh); put("auth", keys.authText) })
            // "apns" asks Evey for the small record size, which Firebase needs as much as Apple does.
            put("platform", "apns")
            put("consent", true)
        }
        try {
            val reply = library.api.send("POST", "/api/v1/push/web/register", emptyList(), body.toString())
            if (reply.ok) {
                prefs(context).edit().putString(endpointKey(accountId), endpoint).apply()
            } else {
                ZelefinLog.info("Push", "Evey did not take the registration")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            ZelefinLog.info("Push", "Evey registration failed: ${e.message}")
        }
    }

    suspend fun remove(context: Context, library: EveyLibrary, accountId: String) {
        val endpoint = prefs(context).getString(endpointKey(accountId), null) ?: return
        prefs(context).edit().remove(endpointKey(accountId)).apply()
        try {
            library.api.send("DELETE", "/api/v1/push/web/unregister", listOf("endpoint" to endpoint))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
        }
    }

    /** Earlier versions joined a channel on the relay, fed by a webhook. Leaving it stops the same alert arriving twice. */
    private suspend fun removeLegacy(context: Context, accountId: String) {
        val text = prefs(context).getString(accountId, null) ?: return
        val old = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull()
        val channel = old?.str("channelId")
        val device = old?.str("deviceId")
        val manageKey = old?.str("manageKey")
        val answered = if (channel == null || device == null || manageKey == null) true else withContext(Dispatchers.IO) {
            val request = Request.Builder()
                .url("$BASE/evey/v2/channels/$channel/devices/$device")
                .delete()
                .header("Authorization", "Bearer $manageKey")
                .build()
            // Kept until the relay answers, so a launch without network tries again.
            runCatching { GatewayHttp.client.newCall(request).execute().close() }.isSuccess
        }
        if (answered) prefs(context).edit().remove(accountId).remove("names.$accountId").apply()
    }
}

suspend fun EveyLibrary.accountUserId(): String? = try {
    api.get("/api/v1/users/me").str("id")
} catch (e: kotlin.coroutines.cancellation.CancellationException) {
    throw e
} catch (_: Exception) {
    null
}

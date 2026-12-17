package app.zelefin.client.evey

import app.zelefin.client.network.GatewayHttp
import app.zelefin.core.AccessGateway
import app.zelefin.core.LenientJson
import app.zelefin.core.ServerUrl
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.objects
import app.zelefin.core.str
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** The tokens of one Evey sign-in, and the profile they act as. */
data class EveyTokens(val access: String, val refresh: String)

data class EveyProfile(
    val id: String,
    val name: String,
    val avatarUrl: String?,
    val hasPin: Boolean,
    val isKids: Boolean,
    val isDefault: Boolean,
)

data class EveyLogin(val tokens: EveyTokens, val userId: String, val userName: String)

/**
 * Evey's REST API. The session token lives 15 minutes; a 401 renews it with the refresh token (which
 * rotates) and retries once. Media URLs carry a stream token or none (artwork is public).
 */
class EveyApi(
    val baseUrl: String,
    accessToken: String,
    refreshToken: String,
    @Volatile var profileId: String?,
    val deviceId: String,
    private val onTokens: (EveyTokens) -> Unit = {},
) {
    @Volatile
    var accessToken: String = accessToken
        private set

    @Volatile
    var refreshToken: String = refreshToken
        private set

    private val renewal = Mutex()

    class Reply(val status: Int, val body: String) {
        val ok: Boolean get() = status in 200..299
        fun json(): JsonObject = LenientJson.objectOrNull(body) ?: JsonObject(emptyMap())
    }

    suspend fun get(path: String, query: List<Pair<String, String?>> = emptyList()): JsonObject = expect(send("GET", path, query)).json()

    suspend fun post(path: String, json: JsonObject? = null, query: List<Pair<String, String?>> = emptyList()): JsonObject =
        expect(send("POST", path, query, (json ?: JsonObject(emptyMap())).toString())).json()

    suspend fun send(method: String, path: String, query: List<Pair<String, String?>> = emptyList(), json: String? = null): Reply {
        val first = once(method, path, query, json)
        if (first.status != 401) return first
        val stale = accessToken
        renewal.withLock {
            if (accessToken == stale) renew()
        }
        return once(method, path, query, json)
    }

    /** Replaces a profile's picture. Evey takes it as a multipart form with the file in `avatar`. */
    suspend fun uploadAvatar(profileId: String, jpeg: ByteArray) {
        suspend fun attempt(): Reply = withContext(Dispatchers.IO) {
            val form = okhttp3.MultipartBody.Builder()
                .setType(okhttp3.MultipartBody.FORM)
                .addFormDataPart("avatar", "avatar.jpg", jpeg.toRequestBody("image/jpeg".toMediaType()))
                .build()
            val request = Request.Builder()
                .url(url("/api/v1/profiles/$profileId/avatar"))
                .header("Accept", "application/json")
                .header("Authorization", "Bearer $accessToken")
                .post(form)
                .build()
            execute(GatewayHttp.client, request)
        }
        val first = attempt()
        if (first.status != 401) {
            expect(first)
            return
        }
        val stale = accessToken
        renewal.withLock { if (accessToken == stale) renew() }
        expect(attempt())
    }

    /** A call made as an installed plugin, with the token Evey minted for it and this user. */
    suspend fun plugin(method: String, path: String, token: String, query: List<Pair<String, String?>> = emptyList(), json: String? = null): Reply =
        expect(once(method, path, query, json, token))

    private suspend fun once(method: String, path: String, query: List<Pair<String, String?>>, json: String?, token: String? = null): Reply =
        withContext(Dispatchers.IO) {
            val body = json?.toRequestBody(JsonType) ?: if (method == "GET" || method == "DELETE") null else ByteArray(0).toRequestBody(null)
            val request = Request.Builder()
                .url(url(path, query))
                .header("Accept", "application/json")
                .header("Authorization", "Bearer ${token ?: accessToken}")
                .method(method, body)
                .build()
            execute(GatewayHttp.client, request)
        }

    private suspend fun renew() {
        val body = buildJsonObject {
            put("refreshToken", refreshToken)
            profileId?.let { put("profileId", it) }
        }.toString()
        val reply = plain(baseUrl, "POST", "/api/v1/auth/refresh", body, persistent = true)
        if (!reply.ok) throw ZelefinException.server("Evey ended this sign-in. Sign in again.")
        val tokens = tokensFrom(reply.json()) ?: throw ZelefinException.server("Evey did not renew the sign-in.")
        accessToken = tokens.access
        refreshToken = tokens.refresh
        onTokens(tokens)
    }

    /** An absolute URL; artwork needs no token, so none is added. */
    fun url(path: String, query: List<Pair<String, String?>> = emptyList()): String {
        val joined = ServerUrl.join(baseUrl, path)?.toHttpUrlOrNull() ?: throw ZelefinException.invalidServerUrl()
        return joined.newBuilder().apply {
            query.forEach { (name, value) -> if (value != null) addQueryParameter(name, value) }
        }.build().toString()
    }

    fun expect(reply: Reply): Reply {
        if (reply.ok) return reply
        val message = reply.json().str("message")
        throw ZelefinException.server(
            message ?: when (reply.status) {
                401 -> "Evey did not accept this sign-in. Sign in again."
                403 -> "Evey does not allow this profile to do that."
                404 -> "Evey could not find that."
                in 500..599 -> "Evey had a problem (${reply.status}). Try again."
                else -> "Evey answered HTTP ${reply.status}."
            },
        )
    }

    companion object {
        private val JsonType = "application/json".toMediaType()

        private val probeClient: OkHttpClient by lazy {
            GatewayHttp.client.newBuilder().callTimeout(10, TimeUnit.SECONDS).build()
        }

        private fun execute(client: OkHttpClient, request: Request): Reply =
            client.newCall(request).execute().use { response ->
                val text = response.body?.string().orEmpty()
                val headers = response.headers.names().associateWith { response.header(it).orEmpty() }
                if (AccessGateway.isChallenge(response.code, headers, text)) throw ZelefinException.accessGateway()
                Reply(response.code, text)
            }

        private suspend fun plain(
            baseUrl: String,
            method: String,
            path: String,
            json: String? = null,
            bearer: String? = null,
            persistent: Boolean = false,
            client: OkHttpClient = GatewayHttp.client,
        ): Reply = withContext(Dispatchers.IO) {
            val url = ServerUrl.join(baseUrl, path) ?: throw ZelefinException.invalidServerUrl()
            val builder = Request.Builder().url(url).header("Accept", "application/json")
            if (persistent) builder.header("X-Persistent-Session", "true")
            bearer?.let { builder.header("Authorization", "Bearer $it") }
            builder.method(method, json?.toRequestBody(JsonType) ?: if (method == "GET") null else ByteArray(0).toRequestBody(null))
            execute(client, builder.build())
        }

        private fun tokensFrom(json: JsonObject): EveyTokens? {
            val access = json.str("accessToken") ?: return null
            val refresh = json.str("refreshToken") ?: return null
            return EveyTokens(access, refresh)
        }

        /** `/api/v1/setup/status`, the open endpoint that only Evey answers; the server name, or null when it isn't Evey. */
        suspend fun detect(baseUrl: String): String? = runCatching {
            val reply = plain(baseUrl, "GET", "/api/v1/setup/status", client = probeClient)
            val json = reply.json()
            if (!reply.ok || json["setupComplete"] == null) null else json.str("serverName") ?: "Evey"
        }.getOrNull()

        /** Starts a Quick Connect request: this device shows the code, a signed-in device approves it. */
        suspend fun quickConnectInitiate(baseUrl: String): app.zelefin.core.QuickConnectHandshake {
            val reply = plain(baseUrl, "POST", "/api/v1/auth/quick-connect/initiate", "{}")
            if (!reply.ok) throw ZelefinException.server(reply.json().str("message") ?: "Evey could not start Quick Connect.")
            val json = reply.json()
            val code = json.str("code").orEmpty()
            if (code.isBlank()) throw ZelefinException.quickConnectUnavailable()
            // Evey approves the code's last six characters too, so that is what the screen shows; the full code is kept to poll.
            return app.zelefin.core.QuickConnectHandshake(code.takeLast(6).uppercase(), code)
        }

        /** The sign-in once another device approved [code]; Evey answers it a single time. Null until then. */
        suspend fun quickConnectCheck(baseUrl: String, code: String): EveyLogin? {
            val reply = plain(baseUrl, "GET", "/api/v1/auth/quick-connect/${java.net.URLEncoder.encode(code, "UTF-8")}", persistent = true)
            if (reply.status == 404) throw ZelefinException.quickConnectExpired()
            if (!reply.ok) throw ZelefinException.server(reply.json().str("message") ?: "Evey could not check Quick Connect.")
            val json = reply.json()
            if (json["authorized"]?.toString() != "true") return null
            val auth = json["auth"] as? JsonObject ?: return null
            val tokens = tokensFrom(auth) ?: return null
            // Quick Connect answers without the user, so ask who the token belongs to.
            val user = auth["user"] as? JsonObject
                ?: plain(baseUrl, "GET", "/api/v1/users/me", bearer = tokens.access).takeIf { it.ok }?.json()
                ?: throw ZelefinException.missingUser()
            val id = user.str("id") ?: throw ZelefinException.missingUser()
            return EveyLogin(tokens, id, user.str("username") ?: "Evey")
        }

        suspend fun login(baseUrl: String, username: String, password: String): EveyLogin {
            val body = buildJsonObject {
                put("username", username)
                put("password", password)
            }.toString()
            val reply = plain(baseUrl, "POST", "/api/v1/auth/login", body, persistent = true)
            if (reply.status == 401 || reply.status == 400) {
                throw ZelefinException.server(reply.json().str("message") ?: "Evey did not accept that username or password.")
            }
            val json = reply.json()
            if (!reply.ok) throw ZelefinException.server("Evey could not sign in (HTTP ${reply.status}).")
            val tokens = tokensFrom(json) ?: throw ZelefinException.server("Evey did not return a sign-in.")
            val user = json["user"] as? JsonObject ?: throw ZelefinException.missingUser()
            val id = user.str("id") ?: throw ZelefinException.missingUser()
            return EveyLogin(tokens, id, user.str("username") ?: username)
        }

        suspend fun profiles(baseUrl: String, accessToken: String, userId: String): List<EveyProfile> {
            val reply = plain(baseUrl, "GET", "/api/v1/users/$userId/profiles", bearer = accessToken)
            if (!reply.ok) throw ZelefinException.server(reply.json().str("message") ?: "Evey could not list the profiles.")
            return reply.json().objects("profiles").mapNotNull { raw ->
                val id = raw.str("id") ?: return@mapNotNull null
                // Evey serves a picture from the profile, not from the stored file path (that address is its web app).
                val avatar = raw.str("avatarPath")?.takeIf { it.isNotBlank() }?.let { ServerUrl.join(baseUrl, "/api/v1/profiles/$id/avatar") }
                EveyProfile(
                    id = id,
                    name = raw.str("name") ?: "Profile",
                    avatarUrl = avatar,
                    hasPin = raw.bool("hasPin") == true,
                    isKids = raw.bool("isKids") == true,
                    isDefault = raw.bool("isDefault") == true,
                )
            }
        }

        suspend fun verifyPin(baseUrl: String, accessToken: String, profileId: String, pin: String): String {
            val body = buildJsonObject { put("pin", pin) }.toString()
            val reply = plain(baseUrl, "POST", "/api/v1/profiles/$profileId/parental/verify-pin", body, bearer = accessToken)
            val json = reply.json()
            val token = json.str("pinToken")
            if (!reply.ok || json.bool("valid") != true || token == null) throw ZelefinException.server("That PIN is not right. Try again.")
            return token
        }

        /** A refresh that names the profile (and carries the PIN proof when it has one) is how a profile is picked. */
        suspend fun switchProfile(baseUrl: String, refreshToken: String, profileId: String, pinToken: String?): EveyTokens {
            val body = buildJsonObject {
                put("refreshToken", refreshToken)
                put("profileId", profileId)
                pinToken?.let { put("pinToken", it) }
            }.toString()
            val reply = plain(baseUrl, "POST", "/api/v1/auth/refresh", body, persistent = true)
            if (!reply.ok) throw ZelefinException.server(reply.json().str("message") ?: "Evey could not open that profile.")
            return tokensFrom(reply.json()) ?: throw ZelefinException.server("Evey did not return a sign-in.")
        }
    }
}

package app.zelefin.client.evey

import app.zelefin.client.network.GatewayHttp
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.dbl
import app.zelefin.core.obj
import app.zelefin.core.str
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener

/**
 * Watch together on Evey. A room is made for one title and joined with its code; play, pause, and
 * seek travel over the room's socket (iOS `EveyWatchRoom`).
 *
 * Evey counts members by account and passes nothing between two devices on the same one, so the
 * room's saved position is also read every couple of seconds. There is no REST leave: it would drop
 * the whole account, and close the room on its other devices. Closing the socket is enough, as
 * Evey removes a member with their last connection.
 */
class EveyWatchRoom(private val api: EveyApi) {
    data class Room(val id: String, val code: String, val mediaId: String)

    /** What the room says to do. `playing` is null when only the position is meant. */
    fun interface Listener {
        fun onRoom(type: String, positionSeconds: Double, playing: Boolean?)
    }

    var listener: Listener? = null

    @Volatile
    private var roomId: String? = null
    @Volatile
    private var socket: WebSocket? = null

    /** A guest asks the room where it is once, after its own player has started. */
    private var needsCatchUp = false
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var poller: Job? = null
    private var seen: Pair<Boolean, Long>? = null

    /** Positions this device sent, so reading them back doesn't move its own player. */
    private val sent = ArrayDeque<Long>()

    /** Makes a room for a title; others join with the returned code. */
    suspend fun create(mediaId: String): Room {
        leave()
        val raw = api.post(
            "/api/v1/syncplay/rooms",
            buildJsonObject {
                put("mediaId", mediaId)
                put("name", "Watch Together")
                put("mediaType", "video")
            },
        )
        val id = raw.str("id") ?: throw ZelefinException.server("Evey didn't open a room.")
        enter(id)
        return Room(id, raw.str("code").orEmpty(), mediaId)
    }

    suspend fun join(code: String): Room {
        leave()
        val tidy = code.trim().uppercase()
        val raw = try {
            api.post("/api/v1/syncplay/join", buildJsonObject { put("code", tidy) })
        } catch (failure: ZelefinException) {
            // Evey says this for a title outside the account's libraries or rating.
            if (failure.message?.contains("media not found", ignoreCase = true) != true) throw failure
            throw ZelefinException.server("This profile can't open what that room is watching. Check its library access and age limit in Evey.")
        }
        val id = raw.str("roomId")
        val media = raw.str("mediaId")
        if (id == null || media == null) throw ZelefinException.server("There's no room with that code.")
        needsCatchUp = true
        enter(id)
        return Room(id, tidy, media)
    }

    fun leave() {
        poller?.cancel()
        poller = null
        socket?.close(1000, null)
        socket = null
        needsCatchUp = false
        roomId = null
        seen = null
        synchronized(sent) { sent.clear() }
    }

    /** Pulls everyone else to where this device is. */
    fun syncEveryone(positionSeconds: Double) = send("resync", positionSeconds)

    /**
     * Moves this device alone to where the room is. A new connection is answered with the live
     * position; asking over the old one can be answered to another device on the same account.
     */
    fun catchUp() {
        roomId?.let(::connect)
    }

    fun send(type: String, positionSeconds: Double? = null) {
        val message = buildJsonObject {
            put("type", type)
            if (positionSeconds != null) put("positionMs", (positionSeconds * 1000).toLong())
        }
        if (positionSeconds != null) {
            synchronized(sent) {
                sent.addLast((positionSeconds * 1000).toLong())
                if (sent.size > 8) sent.removeFirst()
            }
        }
        socket?.send(message.toString())
    }

    fun playerIsReady() {
        if (!needsCatchUp) return
        needsCatchUp = false
        send("catch_up")
    }

    private fun enter(id: String) {
        roomId = id
        connect(id)
        poller = scope.launch {
            var tick = 0
            while (isActive) {
                runCatching { poll(id) }
                // Evey hangs up on a socket that says nothing for a minute, and closes the room
                // with its last connection. A type it doesn't know is read and ignored.
                if (++tick % 10 == 0) send("ping")
                delay(POLL_MS)
            }
        }
    }

    private suspend fun poll(id: String) {
        val state = api.get("/api/v1/syncplay/rooms/$id").obj("state") ?: return
        val playing = state.bool("playing") == true
        val milliseconds = state.str("positionMs")?.toLongOrNull() ?: state.dbl("positionMs")?.toLong() ?: 0L
        val now = playing to milliseconds
        if (roomId != id) return
        // The room is still there but our connection to it dropped.
        if (socket == null) connect(id)
        if (now == seen) return
        val isFirst = seen == null
        seen = now
        if (isFirst || synchronized(sent) { milliseconds in sent }) return
        // Evey doesn't say when the position was saved; on average it was half a poll ago.
        val age = if (playing) POLL_MS / 2 else 0L
        listener?.onRoom("state", (milliseconds + age) / 1000.0, playing)
    }

    private fun connect(id: String) {
        var replaced = socket
        val address = api.url("/api/v1/syncplay/rooms/$id/ws").toHttpUrlOrNull() ?: return
        val origin = address.newBuilder().encodedPath("/").query(null).build().toString().removeSuffix("/")
        val request = Request.Builder()
            .url(address)
            .header("Authorization", "Bearer ${api.accessToken}")
            // Evey refuses the socket unless it names the server's own origin.
            .header("Origin", origin)
            .build()
        val client = GatewayHttp.client.newBuilder().pingInterval(20, TimeUnit.SECONDS).callTimeout(0, TimeUnit.SECONDS).build()
        socket = client.newWebSocket(
            request,
            object : WebSocketListener() {
                override fun onMessage(webSocket: WebSocket, text: String) {
                    // Only now, so the account is never without a connection, which would end the room.
                    replaced?.close(1000, null)
                    replaced = null
                    handle(text)
                }
                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = lost(webSocket)

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = lost(webSocket)
            },
        )
    }

    private fun lost(webSocket: WebSocket) {
        if (socket === webSocket) socket = null
    }

    private fun handle(text: String) {
        val message = EveyApi.Reply(200, text).json()
        val type = message.str("type") ?: return
        val milliseconds = message.dbl("positionMs") ?: message.str("positionMs")?.toDoubleOrNull() ?: return
        listener?.onRoom(type, milliseconds / 1000, message.bool("playing"))
    }

    private companion object {
        const val POLL_MS = 2_000L
    }
}

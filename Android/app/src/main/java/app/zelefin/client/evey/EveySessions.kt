package app.zelefin.client.evey

import app.zelefin.client.jellyfin.RemoteSession
import app.zelefin.client.jellyfin.SessionControl
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import app.zelefin.core.ZelefinException
import app.zelefin.core.bool
import app.zelefin.core.objects
import app.zelefin.core.str
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Who is playing what on an Evey server (iOS `EveySessions`). Only an administrator may see or
// steer it, and Evey's players understand pause, play, stop and a message.

suspend fun EveyLibrary.playbackSessions(): List<RemoteSession> {
    if (!isServerAdmin()) throw ZelefinException.server("Only an administrator can see this server’s sessions.")
    return api.get("/api/v1/admin/sessions/active").objects("sessions").mapNotNull { raw ->
        val user = raw.str("username") ?: "User"
        val profile = raw.str("profileName")?.takeIf { it.isNotEmpty() && it != user }
        val title = listOfNotNull(raw.str("seriesTitle"), raw.str("mediaTitle")).filter { it.isNotEmpty() }.joinToString(" · ")
        val method = raw.str("playMethod")?.lowercase().orEmpty()
        val playing = raw.str("mediaItemId")?.let { id ->
            MediaItem(
                id = id,
                name = raw.str("mediaTitle") ?: "Untitled",
                kind = if (raw.str("mediaType")?.lowercase()?.contains("episode") == true) MediaKind.Episode else MediaKind.Movie,
                posterUrl = api.url("/api/v1/media/$id/artwork/poster", listOf("w" to "400")),
            )
        }
        RemoteSession(
            id = raw.str("sessionId") ?: return@mapNotNull null,
            userId = raw.str("userId"),
            userName = if (profile == null) user else "$user ($profile)",
            userImageTag = null,
            client = raw.str("deviceType").orEmpty(),
            deviceName = raw.str("deviceName") ?: "Device",
            deviceType = null,
            deviceId = null,
            applicationVersion = null,
            remoteEndPoint = raw.str("clientIp")?.takeIf { it.isNotEmpty() },
            supportsRemoteControl = false,
            supportsMediaControl = true,
            nowPlaying = playing,
            nowPlayingName = title.ifEmpty { null },
            nowViewingName = null,
            position = (raw.str("positionMs")?.toDoubleOrNull() ?: 0.0) / 1000,
            runtime = raw.str("durationMs")?.toDoubleOrNull()?.let { it / 1000 },
            isPaused = raw.bool("isPaused") == true,
            isMuted = false,
            canSeek = false,
            volumeLevel = null,
            playMethod = when {
                "transcode" in method -> "Transcode"
                "direct" in method -> "Direct Play"
                else -> ""
            },
            transcoding = emptyList(),
            supportedCommands = setOf("DisplayMessage"),
            canSkip = false,
        )
    }
}

private suspend fun EveyLibrary.command(sessionId: String, command: String) {
    api.post("/api/v1/admin/sessions/$sessionId/command", buildJsonObject { put("command", command) })
}

suspend fun EveyLibrary.sendSessionControl(session: RemoteSession, control: SessionControl) {
    when (control) {
        SessionControl.PlayPause -> command(session.id, if (session.isPaused) "play" else "pause")
        SessionControl.Stop -> command(session.id, "stop")
        else -> throw ZelefinException.server("Evey can’t do that remotely.")
    }
}

suspend fun EveyLibrary.sendSessionMessage(sessionId: String, text: String) {
    if (text.isNotBlank()) command(sessionId, "message:${text.trim()}")
}

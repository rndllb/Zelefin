package app.zelefin.client.evey

import app.zelefin.client.JellyfinPlaybackPreferences
import app.zelefin.client.ServerLanguageCode
import app.zelefin.core.arr
import app.zelefin.core.bool
import app.zelefin.core.obj
import app.zelefin.core.str
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import org.jellyfin.sdk.model.api.SubtitlePlaybackMode

/** Audio and subtitle choices Evey keeps in the profile's free-form `preferences` map. */
suspend fun EveyLibrary.playbackPreferences(): JellyfinPlaybackPreferences {
    val account = api.get("/api/v1/users/me").str("id") ?: return JellyfinPlaybackPreferences()
    val profiles = api.get("/api/v1/users/$account/profiles").arr("profiles").orEmpty()
    val stored = profiles.map { it.jsonObject }.firstOrNull { it.str("id") == profileId }?.obj("preferences")
    return JellyfinPlaybackPreferences(
        audioLanguage = ServerLanguageCode.fromServer(stored?.str("audioLanguage")),
        playDefaultAudioTrack = stored?.bool("playDefaultAudioTrack") ?: false,
        subtitleLanguage = ServerLanguageCode.fromServer(stored?.str("subtitleLanguage")),
        subtitleMode = stored?.str("subtitleMode")
            ?.let { raw -> SubtitlePlaybackMode.entries.firstOrNull { it.serialName == raw } }
            ?: SubtitlePlaybackMode.DEFAULT,
    )
}

suspend fun EveyLibrary.savePlaybackPreferences(preferences: JellyfinPlaybackPreferences) {
    val body = buildJsonObject {
        put(
            "preferences",
            buildJsonObject {
                put("audioLanguage", ServerLanguageCode.toServer(preferences.audioLanguage))
                put("playDefaultAudioTrack", preferences.playDefaultAudioTrack)
                put("subtitleLanguage", ServerLanguageCode.toServer(preferences.subtitleLanguage))
                put("subtitleMode", preferences.subtitleMode.serialName)
            },
        )
    }
    api.expect(api.send("PATCH", "/api/v1/profiles/$profileId", json = body.toString()))
}

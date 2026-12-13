import Foundation
import JellyfinAPI

/// Audio and subtitle choices Evey keeps on the profile (`preferences`, a free-form map). The server merges
/// what a PATCH sends, so each save only names the keys it owns.
extension EveyLibraryClient {
    func playbackPreferences() async throws -> JellyfinPlaybackPreferences {
        let me = try JSONSerialization.jsonObject(with: await api.data("GET", "/api/v1/users/me")) as? [String: Any]
        guard let accountID = me?["id"] as? String else { return JellyfinPlaybackPreferences() }
        let listed = try JSONSerialization.jsonObject(
            with: await api.data("GET", "/api/v1/users/\(accountID)/profiles")
        ) as? [String: Any]
        let profiles = listed?["profiles"] as? [[String: Any]] ?? []
        let stored = profiles.first { ($0["id"] as? String) == userID }?["preferences"] as? [String: Any] ?? [:]
        var preferences = JellyfinPlaybackPreferences()
        preferences.audioLanguage = ServerLanguageCode.fromServer(stored["audioLanguage"] as? String)
        preferences.playDefaultAudioTrack = stored["playDefaultAudioTrack"] as? Bool ?? false
        preferences.subtitleLanguage = ServerLanguageCode.fromServer(stored["subtitleLanguage"] as? String)
        if let raw = stored["subtitleMode"] as? String, let mode = SubtitlePlaybackMode(rawValue: raw) {
            preferences.subtitleMode = mode
        }
        return preferences
    }

    func savePlaybackPreferences(_ preferences: JellyfinPlaybackPreferences) async throws {
        let body = try api.json(["preferences": [
            "audioLanguage": ServerLanguageCode.toServer(preferences.audioLanguage),
            "playDefaultAudioTrack": preferences.playDefaultAudioTrack,
            "subtitleLanguage": ServerLanguageCode.toServer(preferences.subtitleLanguage),
            "subtitleMode": preferences.subtitleMode.rawValue
        ] as [String: Any]])
        _ = try await api.data("PATCH", "/api/v1/profiles/\(userID)", body: body)
    }
}

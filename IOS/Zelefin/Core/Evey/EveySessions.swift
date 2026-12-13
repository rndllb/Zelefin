import Foundation
import JellyfinAPI

/// Who is playing what on an Evey server. Only an administrator may see or steer it, and Evey's
/// players understand pause, play, stop and a message.
extension EveyLibraryClient: RemoteSessionServing {
    func playbackSessions(activeWithinSeconds: Int) async throws -> [PlaybackSession] {
        guard await isServerAdmin() else { throw ZelefinError.server("Only an administrator can see this server’s sessions.") }
        struct Response: Decodable {
            struct Session: Decodable {
                var sessionId: String
                var userId: String?
                var username: String?
                var profileName: String?
                var mediaItemId: String?
                var mediaTitle: String?
                var mediaType: String?
                var seriesTitle: String?
                var deviceName: String?
                var deviceType: String?
                var clientIp: String?
                var positionMs: String?
                var durationMs: String?
                var isPaused: Bool?
                var playMethod: String?
            }
            var sessions: [Session]?
        }
        let response = try await api.decode(Response.self, "/api/v1/admin/sessions/active")
        return PlaybackSession.sorted((response.sessions ?? []).map { raw in
            let user = raw.username ?? "User"
            let profile = raw.profileName.flatMap { $0.isEmpty || $0 == user ? nil : $0 }
            let title = [raw.seriesTitle, raw.mediaTitle].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            let method = raw.playMethod?.lowercased() ?? ""
            let playing = raw.mediaItemId.flatMap { id in
                EveyMapper.item(
                    EveyMedia(id: id, title: raw.mediaTitle),
                    as: raw.mediaType?.lowercased().contains("episode") == true ? .episode : .movie
                )
            }
            return PlaybackSession(
                id: raw.sessionId,
                userID: raw.userId,
                userName: profile.map { "\(user) (\($0))" } ?? user,
                userImageTag: nil,
                client: raw.deviceType ?? "",
                deviceName: raw.deviceName ?? "Device",
                deviceType: nil,
                deviceID: nil,
                applicationVersion: nil,
                remoteEndPoint: raw.clientIp.flatMap { $0.isEmpty ? nil : $0 },
                isActive: true,
                supportsRemoteControl: false,
                supportsMediaControl: true,
                nowPlaying: playing,
                nowPlayingName: title.isEmpty ? nil : title,
                nowViewingName: nil,
                position: (Double(raw.positionMs ?? "") ?? 0) / 1000,
                runtime: Double(raw.durationMs ?? "").map { $0 / 1000 },
                isPaused: raw.isPaused ?? false,
                isMuted: false,
                canSeek: false,
                volumeLevel: nil,
                playMethod: method.contains("transcode") ? .transcode : method.contains("direct") ? .directPlay : .unknown,
                transcoding: nil,
                lastActivity: Date(),
                lastPlaybackCheckIn: nil,
                supportedCommands: [],
                canSkip: false
            )
        })
    }

    func sendPlaystate(sessionID: String, command: PlaystateCommand, seekPosition: TimeInterval?) async throws {
        switch command {
        case .pause: try await send("pause", to: sessionID)
        case .unpause: try await send("play", to: sessionID)
        case .stop: try await send("stop", to: sessionID)
        default: throw ZelefinError.server("Evey can’t do that remotely.")
        }
    }

    func sendSessionCommand(sessionID: String, command: GeneralCommandType) async throws {
        throw ZelefinError.server("Evey can’t do that remotely.")
    }

    func sendSessionMessage(sessionID: String, text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try await send("message:\(trimmed)", to: sessionID)
    }

    private func send(_ command: String, to sessionID: String) async throws {
        _ = try await api.data("POST", "/api/v1/admin/sessions/\(sessionID)/command", body: api.json(["command": command]))
    }
}

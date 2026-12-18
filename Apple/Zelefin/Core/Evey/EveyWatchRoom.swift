import Foundation

/// Watch together on Evey. A room is made for one title and joined with its code; play, pause,
/// and seek travel over the room's socket.
///
/// Evey counts members by account and passes nothing between two devices on the same one, so the
/// room's saved position is also read every couple of seconds. There is no REST leave: it would
/// drop the whole account, and close the room on its other devices. Closing the socket is enough,
/// as Evey removes a member with their last connection.
@MainActor
final class EveyWatchRoom {
    private struct Room: Decodable {
        var id: String?
        var roomId: String?
        var code: String?
        var mediaId: String?
    }

    private struct Message: Decodable {
        var type: String
        var positionMs: EveyInt?
        var playing: Bool?
    }

    private struct Snapshot: Decodable {
        struct State: Decodable, Equatable {
            var playing: Bool?
            var positionMs: EveyInt?
        }

        var state: State?
    }

    private static let pollSeconds = 2.0

    private let api: EveyAPI
    private var roomID: String?
    private var socket: URLSessionWebSocketTask?
    private var listener: Task<Void, Never>?
    private var poller: Task<Void, Never>?
    private var seen: Snapshot.State?
    /// Positions this device sent, so reading them back doesn't move its own player.
    private var sent: [Int64] = []
    /// A guest asks the room where it is once, after its own player has started.
    private var needsCatchUp = false

    nonisolated init(api: EveyAPI) {
        self.api = api
    }

    static func name(code: String) -> String { "Room \(code)" }

    /// Makes a room for a title and returns the code others join with.
    func create(mediaID: String) async throws -> (id: String, code: String) {
        await leave()
        let body = try api.json(["mediaId": mediaID, "name": "Watch Together", "mediaType": "video"])
        let room = try await api.decode(Room.self, "/api/v1/syncplay/rooms", method: "POST", body: body)
        guard let id = room.id else { throw ZelefinError.server("Evey didn't open a room.") }
        enter(id)
        return (id, room.code ?? "")
    }

    /// Joins by code and returns the title the room is watching.
    func join(code: String) async throws -> (mediaID: String, roomID: String) {
        await leave()
        let body = try api.json(["code": code.trimmingCharacters(in: .whitespaces).uppercased()])
        let room: Room
        do {
            room = try await api.decode(Room.self, "/api/v1/syncplay/join", method: "POST", body: body)
        } catch where error.localizedDescription.localizedCaseInsensitiveContains("media not found") {
            // Evey says this for a title outside the account's libraries or rating.
            throw ZelefinError.server("This profile can't open what that room is watching. Check its library access and age limit in Evey.")
        }
        guard let id = room.roomId, let media = room.mediaId else {
            throw ZelefinError.server("There's no room with that code.")
        }
        needsCatchUp = true
        enter(id)
        return (media, id)
    }

    func leave() async {
        poller?.cancel()
        poller = nil
        listener?.cancel()
        listener = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        needsCatchUp = false
        roomID = nil
        seen = nil
        sent = []
    }

    /// Pulls everyone else to where this device is, and carries on playing.
    func syncEveryone() async {
        guard let position = RemoteControlHub.shared.playerTime else { return }
        RemoteControlHub.shared.apply(.play)
        await send("resync", position: position)
    }

    /// Moves this device alone to where the room is. A new connection is answered with the live
    /// position; asking over the old one can be answered to another device on the same account.
    func catchUp() {
        guard let roomID else { return }
        connect(roomID)
    }

    func send(_ type: String, position: TimeInterval? = nil) async {
        guard let socket else { return }
        var message: [String: Any] = ["type": type]
        if let position {
            message["positionMs"] = Int(position * 1000)
            if type != "catch_up" {
                sent = Array((sent + [Int64(Int(position * 1000))]).suffix(8))
            }
        }
        guard let data = try? api.json(message), let text = String(data: data, encoding: .utf8) else { return }
        try? await socket.send(.string(text))
    }

    func playerIsReady() async {
        guard needsCatchUp else { return }
        needsCatchUp = false
        await send("catch_up")
    }

    private func enter(_ id: String) {
        roomID = id
        connect(id)
        poller = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                await self?.poll(id)
                tick += 1
                // Evey hangs up on a socket that says nothing for a minute, and closes the room
                // with its last connection. A type it doesn't know is read and ignored.
                if tick % 10 == 0 { await self?.send("ping") }
                try? await Task.sleep(for: .seconds(Self.pollSeconds))
            }
        }
    }

    private func poll(_ id: String) async {
        guard let state = try? await api.decode(Snapshot.self, "/api/v1/syncplay/rooms/\(id)").state,
              roomID == id else { return }
        // The room is still there but our connection to it dropped.
        if socket == nil { connect(id) }
        guard state != seen else { return }
        let isFirst = seen == nil
        seen = state
        let milliseconds = state.positionMs?.value ?? 0
        guard !isFirst, !sent.contains(milliseconds) else { return }
        // Evey doesn't say when the position was saved; on average it was half a poll ago.
        let age = state.playing == true ? Self.pollSeconds / 2 : 0
        follow("state", position: TimeInterval(milliseconds) / 1000 + age, playing: state.playing == true)
    }

    private func connect(_ id: String) {
        let previous = socket
        guard let http = api.url("/api/v1/syncplay/rooms/\(id)/ws"),
              var parts = URLComponents(url: http, resolvingAgainstBaseURL: false) else { return }
        let secure = parts.scheme == "https"
        parts.scheme = secure ? "wss" : "ws"
        guard let url = parts.url else { return }
        var request = URLRequest(url: url)
        AccessGateway.apply(&request)
        request.setValue("Bearer \(api.accessToken)", forHTTPHeaderField: "Authorization")
        // Evey refuses the socket unless it names the server's own origin.
        var origin = URLComponents()
        origin.scheme = secure ? "https" : "http"
        origin.host = parts.host
        origin.port = parts.port
        request.setValue(origin.string, forHTTPHeaderField: "Origin")
        let task = URLSession.shared.webSocketTask(with: request)
        socket = task
        task.resume()
        listener?.cancel()
        listener = Task { [weak self] in
            var replaced = previous
            while !Task.isCancelled {
                guard let received = try? await task.receive() else { break }
                // Only now, so the account is never without a connection, which would end the room.
                replaced?.cancel(with: .goingAway, reason: nil)
                replaced = nil
                guard case let .string(text) = received,
                      let message = try? JSONDecoder().decode(Message.self, from: Data(text.utf8)) else { continue }
                self?.handle(message)
            }
            self?.lost(task)
        }
    }

    private func lost(_ task: URLSessionWebSocketTask) {
        if socket === task { socket = nil }
    }

    private func handle(_ message: Message) {
        guard let milliseconds = message.positionMs else { return }
        follow(message.type, position: TimeInterval(milliseconds.value) / 1000, playing: message.playing == true)
    }

    private func follow(_ type: String, position: TimeInterval, playing: Bool) {
        let hub = RemoteControlHub.shared
        // Small differences are left alone, so an echo of our own command doesn't stutter playback.
        let isApart = abs((hub.playerTime ?? position) - position) > 1.5
        switch type {
        case "play":
            if isApart { hub.apply(.seek(position)) }
            hub.apply(.play)
        case "pause":
            hub.apply(.pause)
            if isApart { hub.apply(.seek(position)) }
        case "seek":
            if isApart { hub.apply(.seek(position)) }
        case "state", "resync":
            if isApart { hub.apply(.seek(position)) }
            hub.apply(playing || type == "resync" ? .play : .pause)
        default:
            break
        }
    }
}

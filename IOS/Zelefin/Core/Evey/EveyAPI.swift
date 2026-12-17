import Foundation

/// Talks to an Evey server. The session token lives 15 minutes, so a 401 renews it with the refresh token (which
/// rotates) and retries once.
final class EveyAPI: @unchecked Sendable {
    let serverURL: URL
    let deviceID: String
    private let lock = NSLock()
    private var access: String
    private var refresh: String
    private var profile: String?
    private var refreshTask: Task<Void, Error>?
    /// Called with every new token pair so the app can save it.
    var onTokens: (@Sendable (_ access: String, _ refresh: String) -> Void)?

    var accessToken: String { lock.withLock { access } }
    var refreshToken: String { lock.withLock { refresh } }
    var profileID: String? { lock.withLock { profile } }

    init(serverURL: URL, accessToken: String, refreshToken: String, profileID: String?, deviceID: String) {
        self.serverURL = serverURL
        self.access = accessToken
        self.refresh = refreshToken
        self.profile = profileID
        self.deviceID = deviceID
    }

    // MARK: Sign-in (no session yet)

    static func setupStatus(at url: URL) async throws -> EveySetupStatus {
        let data = try await plain("GET", url: url, path: "/api/v1/setup/status")
        return try decoder.decode(EveySetupStatus.self, from: data)
    }

    /// True when the address answers like an Evey server.
    static func isEveyServer(at url: URL) async -> Bool {
        guard let status = try? await setupStatus(at: url) else { return false }
        return status.setupComplete != nil
    }

    static func login(url: URL, username: String, password: String) async throws -> EveyAuthResponse {
        let body = try JSONSerialization.data(withJSONObject: ["username": username, "password": password])
        let data = try await plain("POST", url: url, path: "/api/v1/auth/login", body: body, persistent: true)
        return try decoder.decode(EveyAuthResponse.self, from: data)
    }

    // MARK: Quick Connect

    /// Starts a Quick Connect request. This device shows `code`; a signed-in device approves it.
    static func quickConnectInitiate(at url: URL) async throws -> EveyQuickConnect {
        let data = try await plain("POST", url: url, path: "/api/v1/auth/quick-connect/initiate", body: Data("{}".utf8))
        let handshake = try decoder.decode(EveyQuickConnect.self, from: data)
        guard !handshake.code.isEmpty else { throw ZelefinError.quickConnectUnavailable }
        return handshake
    }

    /// The sign-in once another device approved the code. The server answers it a single time.
    static func quickConnectCheck(at url: URL, code: String) async throws -> EveyAuthResponse? {
        let escaped = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
        let data = try await plain("GET", url: url, path: "/api/v1/auth/quick-connect/\(escaped)", persistent: true)
        let status = try decoder.decode(EveyQuickConnectStatus.self, from: data)
        return status.authorized == true ? status.auth : nil
    }

    /// Quick Connect answers without the user, so ask who the token belongs to.
    static func currentUser(at url: URL, accessToken: String) async throws -> EveyUser {
        let data = try await plain("GET", url: url, path: "/api/v1/users/me", bearer: accessToken)
        return try decoder.decode(EveyUser.self, from: data)
    }

    /// Approves a code shown on another device, for the signed-in profile's account.
    func authorizeQuickConnect(code: String) async throws {
        let body = try json(["code": code])
        _ = try await data("POST", "/api/v1/auth/quick-connect/authorize", body: body)
    }

    static func profiles(url: URL, accessToken: String, userID: String) async throws -> [EveyProfile] {
        let data = try await plain("GET", url: url, path: "/api/v1/users/\(userID)/profiles", bearer: accessToken)
        return try decoder.decode(EveyProfileList.self, from: data).profiles ?? []
    }

    static func verifyPIN(url: URL, accessToken: String, profileID: String, pin: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["pin": pin])
        let data = try await plain(
            "POST", url: url, path: "/api/v1/profiles/\(profileID)/parental/verify-pin",
            body: body, bearer: accessToken
        )
        let proof = try decoder.decode(EveyPinProof.self, from: data)
        guard proof.valid == true, let token = proof.pinToken else {
            throw ZelefinError.server("That PIN isn't right.")
        }
        return token
    }

    /// Switches to a profile: a refresh that names it (and carries the PIN proof when the switch needs one).
    static func switchProfile(
        url: URL,
        refreshToken: String,
        profileID: String,
        pinToken: String?
    ) async throws -> EveyAuthResponse {
        var json: [String: Any] = ["refreshToken": refreshToken, "profileId": profileID]
        if let pinToken { json["pinToken"] = pinToken }
        let body = try JSONSerialization.data(withJSONObject: json)
        let data = try await plain("POST", url: url, path: "/api/v1/auth/refresh", body: body, persistent: true)
        return try decoder.decode(EveyAuthResponse.self, from: data)
    }

    // MARK: Authenticated calls

    func data(
        _ method: String = "GET",
        _ path: String,
        query: [(String, String?)] = [],
        body: Data? = nil
    ) async throws -> Data {
        do {
            return try await send(method, path, query: query, body: body)
        } catch EveyError.unauthorized {
            try await renew()
            return try await send(method, path, query: query, body: body)
        }
    }

    func decode<T: Decodable>(
        _ type: T.Type,
        _ path: String,
        query: [(String, String?)] = [],
        method: String = "GET",
        body: Data? = nil
    ) async throws -> T {
        let data = try await data(method, path, query: query, body: body)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw ZelefinError.server("Evey sent an answer Zelefin couldn't read.")
        }
    }

    /// A call made as an installed plugin, with the token Evey minted for it and this user.
    func pluginData(
        _ method: String = "GET",
        _ path: String,
        token: String,
        query: [(String, String?)] = [],
        body: Data? = nil
    ) async throws -> Data {
        try await send(method, path, query: query, body: body, token: token)
    }

    func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    /// A URL the player or image loader opens directly. `token` is a stream token where the route needs one.
    func url(_ path: String, query: [(String, String?)] = []) -> URL? {
        guard let base = ServerURL.resolve(base: serverURL, path: path) else { return nil }
        return ServerURL.appending(query.filter { $0.1 != nil }, to: base)
    }

    /// Replaces a profile's picture. Evey takes it as a multipart form with the file in `avatar`.
    func uploadAvatar(profileID: String, jpeg: Data) async throws {
        let boundary = "ZelefinAvatar-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"avatar\"; filename=\"avatar.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        func attempt() async throws {
            guard let url = url("/api/v1/profiles/\(profileID)/avatar") else { throw ZelefinError.invalidServerURL }
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            _ = try await Self.perform(request)
        }
        do {
            try await attempt()
        } catch EveyError.unauthorized {
            try await renew()
            try await attempt()
        }
    }

    func signOut() async {
        _ = try? await send("POST", "/api/v1/auth/logout", query: [], body: Data("{}".utf8))
    }

    // MARK: Internals

    private func send(_ method: String, _ path: String, query: [(String, String?)], body: Data?, token: String? = nil) async throws -> Data {
        guard let url = url(path, query: query) else { throw ZelefinError.invalidServerURL }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("Bearer \(token ?? accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await Self.perform(request)
    }

    /// One renewal at a time: concurrent 401s wait for the first one's new token.
    private func renew() async throws {
        let task: Task<Void, Error> = lock.withLock {
            if let refreshTask { return refreshTask }
            let created = Task { [self] in
                defer { lock.withLock { refreshTask = nil } }
                let body = try JSONSerialization.data(withJSONObject: [
                    "refreshToken": refreshToken,
                    "profileId": profileID ?? ""
                ].filter { !$0.value.isEmpty })
                let data = try await Self.plain(
                    "POST", url: serverURL, path: "/api/v1/auth/refresh", body: body, persistent: true
                )
                let auth = try Self.decoder.decode(EveyAuthResponse.self, from: data)
                lock.withLock {
                    access = auth.accessToken
                    refresh = auth.refreshToken
                }
                onTokens?(auth.accessToken, auth.refreshToken)
            }
            refreshTask = created
            return created
        }
        try await task.value
    }

    static let decoder: JSONDecoder = JSONDecoder()

    private static func plain(
        _ method: String,
        url: URL,
        path: String,
        body: Data? = nil,
        bearer: String? = nil,
        persistent: Bool = false
    ) async throws -> Data {
        guard let base = ServerURL.resolve(base: url, path: path) else { throw ZelefinError.invalidServerURL }
        var request = URLRequest(url: base, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if persistent { request.setValue("true", forHTTPHeaderField: "X-Persistent-Session") }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await perform(request)
    }

    private static func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await JellyfinNetworking.apiData(for: request)
        guard let http = response as? HTTPURLResponse else { throw ZelefinError.server("No answer from the server.") }
        switch http.statusCode {
        case 200 ..< 300:
            return data
        case 401:
            // A wrong password also answers 401 on sign-in; the caller decides what that means.
            throw EveyError.unauthorized(message: message(in: data))
        default:
            throw ZelefinError.server(message(in: data) ?? "The server answered \(http.statusCode).")
        }
    }

    /// The `message` of a gRPC-style or streaming error body.
    private static func message(in data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["message"] as? String, !text.isEmpty else { return nil }
        return text
    }
}

enum EveyError: Error, LocalizedError {
    case unauthorized(message: String?)

    var errorDescription: String? {
        switch self {
        case let .unauthorized(message): message ?? "Evey rejected the sign-in."
        }
    }
}

extension NSLock {
    fileprivate func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}

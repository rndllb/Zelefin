import Foundation

/// This phone's membership in its Evey server's push channel. Evey cannot push to apps, so one webhook per server
/// feeds Zelefin's push service, and the Zelefin plugin inside Evey vouches for each user's phone. Nothing here
/// needs a webhook per user.
struct EveyPushRegistration: Codable, Equatable, Sendable {
    var channelID: String
    var deviceID: String
    /// Proves this phone owns its membership. Never leaves the phone except to the push service.
    var manageKey: String
    var token: String
    var categoryIDs: [String]
    /// What Evey vouched for when the phone last joined; the push service enforces it.
    var admin: Bool
    var joinedAt: Date
}

struct EveyPushCategory: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let detail: String
    let adminOnly: Bool
    /// The Evey webhook events this category needs ticked.
    let events: [String]

    static let all: [EveyPushCategory] = [
        EveyPushCategory(id: "library", title: "New Titles", detail: "Movies, series and episodes added", adminOnly: false, events: ["media.item.added"]),
        EveyPushCategory(id: "requests", title: "Your Requests", detail: "When a request is answered or ready", adminOnly: false, events: ["media.request.answered", "media.request.available"]),
        EveyPushCategory(id: "adminRequests", title: "New Requests", detail: "When someone requests a title", adminOnly: true, events: ["media.request.created"]),
        EveyPushCategory(id: "playback", title: "Someone Starts Watching", detail: "When another profile starts a title", adminOnly: true, events: ["playback.started"]),
        EveyPushCategory(id: "server", title: "Server Problems", detail: "Failed backups, plugin errors, transcode failures", adminOnly: true, events: ["backup.failed", "plugin.error", "library.prune.suspended", "transcode.failed", "transcoding.derived_cache_full"]),
    ]

    static let defaultIDs: Set<String> = ["library", "requests"]
}

enum EveyPushError: LocalizedError {
    case noPushToken
    case pluginMissing(isAdmin: Bool)
    case notSetUp
    case relay(String)

    var errorDescription: String? {
        switch self {
        case .noPushToken: "This device has no push token yet. Allow notifications, then try again."
        case .pluginMissing(let isAdmin):
            isAdmin
                ? "Install the Zelefin plugin in Evey first: Admin → Plugins → Install Plugin → From URL → \(EveyPushRelay.pluginURL)"
                : "Your Evey administrator needs to install the Zelefin plugin before alerts can reach this device."
        case .notSetUp: "Your Evey administrator hasn't turned on server alerts yet. Ask them to open Zelefin → Settings → Notifications."
        case .relay(let message): message
        }
    }
}

/// Talks to the push service's Evey channel routes (`relay-node/evey-channels.js`).
enum EveyPushRelay {
    static let pluginURL = "https://github.com/rndllb/zelefin-companion-for-evey"

    struct Channel: Decodable {
        let channelId: String
        let ticketKey: String
        let hookSecret: String
        let url: String
    }

    struct Joined: Decodable {
        let deviceId: String
        let manageKey: String
        let admin: Bool
        let categories: [String]
    }

    struct Info: Decodable {
        let verified: Bool
        let url: String
        let hookSecret: String
        let devices: Int
    }

    struct Status: Decodable {
        let verified: Bool
    }

    static func createChannel() async throws -> Channel {
        try decode(try await send("POST", "/evey/v2/channels", manageKey: nil, body: [:]))
    }

    static func join(channelID: String, ticket: String, token: String, categories: [String], name: String) async throws -> Joined {
        let body: [String: Any] = ["platform": "ios", "token": token, "ticket": ticket, "categories": categories, "name": name]
        return try decode(try await send("POST", "/evey/v2/channels/\(channelID)/devices", manageKey: nil, body: body))
    }

    /// The webhook address and secret, for an administrator only: the ticket must come from the admin surface.
    static func info(channelID: String, adminTicket: String) async throws -> Info {
        try decode(try await send("POST", "/evey/v2/channels/\(channelID)/info", manageKey: nil, body: ["ticket": adminTicket]))
    }

    /// An administrator's app tells the push service every profile's name, so alerts can say who.
    static func sendNames(channelID: String, adminTicket: String, names: [String: String]) async {
        _ = try? await send("POST", "/evey/v2/channels/\(channelID)/profiles", manageKey: nil, body: ["ticket": adminTicket, "names": names])
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw EveyPushError.relay("Zelefin's push service did not answer. Try again in a moment.")
        }
        return value
    }

    /// False when the push service no longer knows this phone, so the caller joins again.
    static func update(_ registration: EveyPushRegistration, token: String? = nil, categories: [String]? = nil) async -> Bool {
        var body: [String: Any] = [:]
        if let token { body["token"] = token }
        if let categories { body["categories"] = categories }
        return (try? await send("PUT", device(registration), manageKey: registration.manageKey, body: body)) != nil
    }

    static func status(_ registration: EveyPushRegistration) async -> Status? {
        guard let data = try? await send("GET", device(registration), manageKey: registration.manageKey, body: nil) else { return nil }
        return try? JSONDecoder().decode(Status.self, from: data)
    }

    /// Asks the push service to send this phone a test alert.
    static func sendTest(_ registration: EveyPushRegistration) async -> String? {
        do {
            _ = try await send("POST", device(registration) + "/test", manageKey: registration.manageKey, body: [:])
            return nil
        } catch {
            return "The test alert didn't go out. Check that notifications are allowed, then try again."
        }
    }

    static func remove(_ registration: EveyPushRegistration) async {
        _ = try? await send("DELETE", device(registration), manageKey: registration.manageKey, body: nil)
    }

    private static func device(_ registration: EveyPushRegistration) -> String {
        "/evey/v2/channels/\(registration.channelID)/devices/\(registration.deviceID)"
    }

    private static func send(_ method: String, _ path: String, manageKey: String?, body: [String: Any]?) async throws -> Data {
        var request = URLRequest(url: PushHookRelay.baseURL.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = 20
        if let manageKey { request.setValue("Bearer \(manageKey)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
            throw EveyPushError.relay("Zelefin's push service could not save this device. Try again in a moment.")
        }
        return data
    }
}

extension EveyPushRegistration {
    private static func account(_ accountID: String) -> String { "evey.push.\(accountID)" }

    /// Kept in the Keychain: the manage key is a credential.
    static func saved(for accountID: String) -> EveyPushRegistration? {
        guard let text = SecretStore().load(account: account(accountID)), let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(EveyPushRegistration.self, from: data)
    }

    static func save(_ registration: EveyPushRegistration?, for accountID: String) {
        guard let registration, let data = try? JSONEncoder().encode(registration), let text = String(data: data, encoding: .utf8) else {
            SecretStore().delete(account: account(accountID))
            return
        }
        SecretStore().save(text, account: account(accountID))
    }
}

/// What the Zelefin plugin's surface tells the app: whether the server is set up, and a ticket vouching for this user.
struct EveyPushSurface: Sendable {
    var channelID: String?
    var ticket: String?
}

extension EveyLibraryClient {
    /// The plugin draws a small native document; the `zelefin.*` pairs in it are for the app, the rest is for people.
    func pushSurface(pluginID: String, admin: Bool) async throws -> EveyPushSurface {
        let slot = admin ? "admin.plugin.config" : "settings.user.appearance"
        let data = try await api.data("GET", "/api/v1/plugins/\(pluginID)/sdui/\(slot)", query: [("surface", "mobile"), ("version", "1")])
        var found: [String: String] = [:]
        func walk(_ value: Any) {
            if let object = value as? [String: Any] {
                if let key = object["k"] as? String, key.hasPrefix("zelefin."), let text = object["v"] as? String { found[key] = text }
                object.values.forEach(walk)
            } else if let array = value as? [Any] {
                array.forEach(walk)
            }
        }
        if let json = try? JSONSerialization.jsonObject(with: data) { walk(json) }
        return EveyPushSurface(channelID: found["zelefin.channel"], ticket: found["zelefin.ticket"])
    }

    /// Gives the plugin the channel it signs tickets for. The ticket key is stored encrypted by Evey and never read back.
    func configurePushPlugin(pluginID: String, channelID: String, ticketKey: String) async throws {
        _ = try await api.data("PUT", "/api/v1/admin/plugins/\(pluginID)/config", body: api.json(["values": ["channel_id": channelID, "ticket_key": ticketKey]]))
    }
}

extension SessionStore {
    var eveyPushRegistration: EveyPushRegistration? {
        session.flatMap { EveyPushRegistration.saved(for: $0.accountID) }
    }

    private func eveyPushContext() async throws -> (client: EveyLibraryClient, accountID: String, plugin: String, admin: Bool) {
        guard let accountID = session?.accountID, let client = library as? EveyLibraryClient else {
            throw EveyPushError.relay("Sign in to Evey first.")
        }
        let plugins = await client.installedPlugins()
        guard let plugin = plugins.pushID else { throw EveyPushError.pluginMissing(isAdmin: plugins.isAdmin) }
        return (client, accountID, plugin, plugins.isAdmin)
    }

    /// A fresh ticket for this user. The first administrator to get here sets the server up: one channel, one webhook.
    private func eveyPushTicket(_ context: (client: EveyLibraryClient, accountID: String, plugin: String, admin: Bool)) async throws -> EveyPushSurface {
        var surface = try await context.client.pushSurface(pluginID: context.plugin, admin: context.admin)
        if surface.channelID == nil {
            guard context.admin else { throw EveyPushError.notSetUp }
            let channel = try await EveyPushRelay.createChannel()
            try await context.client.configurePushPlugin(pluginID: context.plugin, channelID: channel.channelId, ticketKey: channel.ticketKey)
            surface = try await context.client.pushSurface(pluginID: context.plugin, admin: true)
        }
        guard surface.channelID != nil, surface.ticket != nil else { throw EveyPushError.notSetUp }
        return surface
    }

    /// Joins the server's push channel (or updates the categories if already joined) and saves what comes back.
    func enableEveyPush(categoryIDs: Set<String>) async throws -> EveyPushRegistration {
        let context = try await eveyPushContext()
        guard let token = PushNotificationCenter.storedToken else { throw EveyPushError.noPushToken }
        let ids = EveyPushCategory.all.map(\.id).filter(categoryIDs.contains)
        if var registration = EveyPushRegistration.saved(for: context.accountID) {
            let stale = Date().timeIntervalSince(registration.joinedAt) > 3 * 86_400
            if !stale {
                if registration.token != token || registration.categoryIDs != ids {
                    if await EveyPushRelay.update(registration, token: token, categories: ids) {
                        registration.token = token
                        registration.categoryIDs = ids
                        EveyPushRegistration.save(registration, for: context.accountID)
                        return registration
                    }
                } else {
                    return registration
                }
            }
        }
        return try await joinEveyPush(context, token: token, categoryIDs: ids)
    }

    private func joinEveyPush(
        _ context: (client: EveyLibraryClient, accountID: String, plugin: String, admin: Bool), token: String, categoryIDs ids: [String]
    ) async throws -> EveyPushRegistration {
        let surface = try await eveyPushTicket(context)
        guard let channelID = surface.channelID, let ticket = surface.ticket else { throw EveyPushError.notSetUp }
        // The person's own display name, so an admin's alert can say who started watching.
        let joined = try await EveyPushRelay.join(channelID: channelID, ticket: ticket, token: token, categories: ids, name: session?.userName ?? "")
        let registration = EveyPushRegistration(
            channelID: channelID, deviceID: joined.deviceId, manageKey: joined.manageKey, token: token,
            categoryIDs: joined.categories, admin: joined.admin, joinedAt: Date()
        )
        EveyPushRegistration.save(registration, for: context.accountID)
        if joined.admin { Task { await syncEveyProfileNames(force: true) } }
        return registration
    }

    /// Proves this phone to the push service again. Every launch does it when due, so a user Evey removed, or an
    /// administrator it demoted, stops getting alerts within days.
    func renewEveyPushIfDue() async {
        guard let accountID = session?.accountID, let registration = EveyPushRegistration.saved(for: accountID),
              Date().timeIntervalSince(registration.joinedAt) > 3 * 86_400
        else { return }
        _ = try? await enableEveyPush(categoryIDs: Set(registration.categoryIDs))
    }

    /// The webhook address and secret an administrator pastes into Evey, once for the whole server.
    func eveyWebhookInfo() async throws -> EveyPushRelay.Info {
        let context = try await eveyPushContext()
        guard context.admin else { throw EveyPushError.relay("Only an Evey administrator can see the webhook.") }
        let surface = try await eveyPushTicket(context)
        guard let channelID = surface.channelID, let ticket = surface.ticket else { throw EveyPushError.notSetUp }
        return try await EveyPushRelay.info(channelID: channelID, adminTicket: ticket)
    }

    /// Administrators only, at most hourly: sends the names of the server's profiles to the push service.
    func syncEveyProfileNames(force: Bool = false) async {
        guard let accountID = session?.accountID, EveyPushRegistration.saved(for: accountID)?.admin == true else { return }
        let key = "zelefin.evey.names.synced.\(accountID)"
        if !force, Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: key) < 3600 { return }
        guard let context = try? await eveyPushContext(), context.admin,
              let surface = try? await eveyPushTicket(context), let channelID = surface.channelID, let ticket = surface.ticket,
              let data = try? await context.client.api.data("GET", "/api/v1/admin/profiles"),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profiles = object["profiles"] as? [[String: Any]]
        else { return }
        var names: [String: String] = [:]
        for profile in profiles {
            if let id = profile["id"] as? String, let name = profile["name"] as? String, !name.isEmpty { names[id] = name }
        }
        guard !names.isEmpty else { return }
        await EveyPushRelay.sendNames(channelID: channelID, adminTicket: ticket, names: names)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
    }

    func disableEveyPush() async {
        guard let accountID = session?.accountID, let registration = EveyPushRegistration.saved(for: accountID) else { return }
        await EveyPushRelay.remove(registration)
        EveyPushRegistration.save(nil, for: accountID)
    }

    /// A new APNs token goes to the push service under the same membership.
    func refreshEveyPushToken(_ token: String) async {
        guard let accountID = session?.accountID, var registration = EveyPushRegistration.saved(for: accountID),
              registration.token != token
        else { return }
        if await EveyPushRelay.update(registration, token: token) {
            registration.token = token
            EveyPushRegistration.save(registration, for: accountID)
        } else {
            _ = try? await enableEveyPush(categoryIDs: Set(registration.categoryIDs))
        }
    }
}

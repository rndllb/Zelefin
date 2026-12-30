import Foundation
import JellyfinAPI

enum ZelefinCompanionPlugin {
    static func isInstalled(names: [String]) -> Bool {
        names.contains { name in
            let compact = name.lowercased().filter(\.isLetter)
            return compact == "zelefin" || compact.contains("jellyfinpluginzelefin")
        }
    }
}

struct CompanionConfig: Equatable, Sendable, Codable {
    var notificationsReady: Bool = false
    /// The Seerr address an administrator saved in the plugin.
    var seerrUrl: String? = nil
}

enum CompanionSettings {
    static let pluginInstalledKey = "zelefin.companion.plugin-installed"

    /// Survives a background launch so this device can register for plugin push.
    static var pluginInstalled: Bool {
        get { UserDefaults.standard.bool(forKey: pluginInstalledKey) }
        set { UserDefaults.standard.set(newValue, forKey: pluginInstalledKey) }
    }
}

struct ZelefinCompanionClient: Sendable {
    private let client: JellyfinClient

    init(client: JellyfinClient) {
        self.client = client
    }

    func config() async -> CompanionConfig? {
        guard let data = await send(path: "/Zelefin/config", method: "GET") else { return nil }
        return try? JSONDecoder().decode(CompanionConfig.self, from: data)
    }

    /// False when the server didn't take it, which leaves this device without alerts.
    @discardableResult
    func registerDevice(token: String) async -> Bool {
        let body = try? JSONSerialization.data(withJSONObject: [
            "token": token,
            "deviceId": DeviceIdentity.deviceID()
        ])
        let saved = await send(path: "/Zelefin/device", method: "POST", body: body) != nil
        if !saved { ZelefinLog.info("Push", "The Zelefin plugin did not take this device's registration") }
        return saved
    }

    /// `POST /Zelefin/notification/test`. Nil when sent, otherwise the plugin's reason.
    func sendTest() async -> String? {
        guard let data = await send(path: "/Zelefin/notification/test", method: "POST") else {
            return "The server could not send a test alert."
        }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if object["ok"] as? Bool == true { return nil }
        return object["error"] as? String ?? "The server could not send a test alert."
    }

    func deleteDevice() async {
        let id = DeviceIdentity.deviceID()
        _ = await send(path: "/Zelefin/device/\(id)", method: "DELETE")
    }

    private func send(path: String, method: String, body: Data? = nil) async -> Data? {
        guard let url = ServerURL.resolve(base: client.configuration.url, path: path, token: client.accessToken) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = client.accessToken {
            request.setValue("MediaBrowser Token=\"\(token)\"", forHTTPHeaderField: "Authorization")
            request.setValue(token, forHTTPHeaderField: "X-Emby-Token")
        }
        do {
            let (data, response) = try await JellyfinNetworking.apiData(for: request)
            guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }
}

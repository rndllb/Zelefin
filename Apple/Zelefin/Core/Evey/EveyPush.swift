import Foundation

/// Push while the app is closed, over Evey's own Web Push (Evey 0.1.24 and later). The device registers an address at
/// `push.zelefin.app` with its server at sign-in; Evey sends it the profile's notifications, encrypted to this device,
/// and the relay passes them to Apple. There is nothing for an administrator to set up.
extension SessionStore {
    private static func eveyPushKey(_ accountID: String) -> String { "zelefin.evey.webpush.\(accountID)" }

    /// True when the server has this device's address for the account.
    static func eveyPushRegistered(accountID: String) -> Bool {
        UserDefaults.standard.string(forKey: eveyPushKey(accountID)) != nil
    }

    /// Registers this device for the signed-in profile, or removes it when notifications are off. Safe to repeat:
    /// registering an address again replaces it, which is also how a profile switch moves it.
    ///
    /// Pass `tokenArrived` when answering a new Apple token. Asking Apple again then would deliver the token again,
    /// which calls back here without end.
    func syncEveyPush(tokenArrived: Bool = false) async {
        #if !os(tvOS)
        guard let accountID = session?.accountID, let client = library as? EveyLibraryClient else { return }
        await removeLegacyEveyPush(accountID: accountID)
        guard LibraryAlertSettings.isEnabled else {
            await removeEveyPush(api: client.api, accountID: accountID)
            return
        }
        if !tokenArrived {
            guard await PushNotificationCenter.requestPermissionIfNeeded() else { return }
        }
        guard let token = PushNotificationCenter.storedToken else { return }
        let endpoint = PushHookRelay.baseURL.appending(path: "wp/apns/\(token)").absoluteString
        let keys = WebPushKeys.savedOrNew()
        do {
            // "apns" makes Evey use a record small enough for Apple.
            _ = try await client.api.data("POST", "/api/v1/push/web/register", body: client.api.json([
                "endpoint": endpoint,
                "keys": ["p256dh": keys.p256dh, "auth": keys.auth.base64URL],
                "platform": "apns",
                "consent": true,
            ]))
            UserDefaults.standard.set(endpoint, forKey: Self.eveyPushKey(accountID))
        } catch {
            ZelefinLog.info("Push", "Evey did not take the registration: \(error.localizedDescription)")
        }
        #endif
    }

    func removeEveyPush(api: EveyAPI, accountID: String) async {
        let key = Self.eveyPushKey(accountID)
        guard let endpoint = UserDefaults.standard.string(forKey: key) else { return }
        UserDefaults.standard.removeObject(forKey: key)
        _ = try? await api.data("DELETE", "/api/v1/push/web/unregister", query: [("endpoint", endpoint)])
    }

    /// Earlier versions joined a channel on the relay, fed by a webhook. Leaving it stops the same alert arriving twice.
    private func removeLegacyEveyPush(accountID: String) async {
        struct Old: Decodable { var channelID, deviceID, manageKey: String }
        let account = "evey.push.\(accountID)"
        guard let data = SecretStore().load(account: account)?.data(using: .utf8),
              let old = try? JSONDecoder().decode(Old.self, from: data)
        else { return }
        var request = URLRequest(url: PushHookRelay.baseURL.appending(path: "evey/v2/channels/\(old.channelID)/devices/\(old.deviceID)"))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(old.manageKey)", forHTTPHeaderField: "Authorization")
        // Kept until the relay answers, so a launch without network tries again.
        guard (try? await URLSession.shared.data(for: request)) != nil else { return }
        SecretStore().delete(account: account)
    }
}

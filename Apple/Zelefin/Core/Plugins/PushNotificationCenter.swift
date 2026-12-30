import Foundation
import UIKit
import UserNotifications

enum PushNotificationCenter {
    private static let tokenKey = "zelefin.push.token"

    static var storedToken: String? {
        get { UserDefaults.standard.string(forKey: tokenKey) }
        set { UserDefaults.standard.set(newValue, forKey: tokenKey) }
    }

    @MainActor private static var tokenArrivals = 0
    @MainActor private static var renewal: Task<Bool, Never>?
    private static let renewedBuildKey = "zelefin.push.renewed-build"

    @MainActor
    static func didRegister(deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        if token != storedToken { ZelefinLog.info("Push", "Apple gave this device a new push token") }
        storedToken = token
        tokenArrivals += 1
        NotificationCenter.default.post(name: .zelefinPushTokenReady, object: storedToken)
    }

    static func requestPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            // A saved token can be dead without iOS replacing it, so each new build asks for a fresh one.
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
            if UserDefaults.standard.string(forKey: renewedBuildKey) != build {
                if await renewToken() { UserDefaults.standard.set(build, forKey: renewedBuildKey) }
            } else {
                await registerForRemoteNotifications()
            }
            return true
        case .denied:
            ZelefinLog.info("Push", "Notifications are off for Zelefin in the device's settings")
            return false
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                if granted {
                    await MainActor.run {
                        registerForRemoteNotifications()
                    }
                }
                return granted
            } catch {
                return false
            }
        @unknown default:
            return false
        }
    }

    /// Gives up the current token and waits for Apple's answer. False when none came.
    @MainActor
    static func renewToken() async -> Bool {
        if let renewal { return await renewal.value }
        let task = Task { @MainActor in
            let old = storedToken
            // iOS can hand the old token straight back the first time, so an unchanged one is asked for again.
            var arrived = await requestFreshToken()
            if arrived, old != nil, storedToken == old { arrived = await requestFreshToken() }
            let result = !arrived ? "Apple did not answer the push token request"
                : storedToken == old ? "Apple kept the same push token" : "Renewed the push token"
            ZelefinLog.info("Push", result)
            return arrived
        }
        renewal = task
        defer { renewal = nil }
        return await task.value
    }

    @MainActor
    private static func requestFreshToken() async -> Bool {
        UIApplication.shared.unregisterForRemoteNotifications()
        try? await Task.sleep(for: .seconds(1))
        // Counted from here, so a late answer to an earlier request isn't taken for this one's.
        let before = tokenArrivals
        registerForRemoteNotifications()
        for _ in 0 ..< 40 where tokenArrivals == before {
            try? await Task.sleep(for: .milliseconds(250))
        }
        return tokenArrivals != before
    }

    @MainActor
    static func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }

    static func itemID(in userInfo: [AnyHashable: Any]) -> String? {
        let keys = ["itemId", "itemID", "id"]
        for key in keys {
            if let value = userInfo[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    static func handle(_ userInfo: [AnyHashable: Any]) {
        guard let itemID = itemID(in: userInfo) else { return }
        NotificationCenter.default.post(name: .zelefinPushOpenItem, object: itemID)
    }
}

extension Notification.Name {
    static let zelefinPushTokenReady = Notification.Name("zelefin.pushTokenReady")
    static let zelefinPushOpenItem = Notification.Name("zelefin.pushOpenItem")
}

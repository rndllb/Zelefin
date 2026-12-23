import UserNotifications

/// Decrypts an Evey alert on the device before it is shown. The relay and Apple only ever carry ciphertext; if the
/// keys can't be read, the placeholder the relay sent is shown.
final class NotificationService: UNNotificationServiceExtension {
    private struct Message: Decodable {
        var title: String
        var body: String?
    }

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent,
              let text = content.userInfo["wp"] as? String, let message = Data(base64Encoded: text),
              let plain = WebPushKeys.saved()?.decrypt(message),
              let alert = try? JSONDecoder().decode(Message.self, from: plain)
        else {
            contentHandler(request.content)
            return
        }
        content.title = alert.title
        content.body = alert.body ?? ""
        contentHandler(content)
    }
}

import CryptoKit
import Foundation

/// This device's half of Web Push (RFC 8291). Evey encrypts each alert to the public key, and only the private key,
/// kept in the Keychain the app shares with its notification extension, can read it.
struct WebPushKeys {
    var privateKey: P256.KeyAgreement.PrivateKey
    var auth: Data

    private static let account = "webpush.keys"

    var p256dh: String { privateKey.publicKey.x963Representation.base64URL }

    /// The saved keys, or nil when this device never registered. The notification extension only reads.
    static func saved() -> WebPushKeys? {
        guard let parts = SecretStore().load(account: account)?.split(separator: ".").map(String.init), parts.count == 2,
              let raw = Data(base64URL: parts[0]), let auth = Data(base64URL: parts[1]),
              let key = try? P256.KeyAgreement.PrivateKey(rawRepresentation: raw)
        else { return nil }
        return WebPushKeys(privateKey: key, auth: auth)
    }

    static func savedOrNew() -> WebPushKeys {
        if let saved = saved() { return saved }
        let keys = WebPushKeys(
            privateKey: P256.KeyAgreement.PrivateKey(),
            auth: SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        )
        SecretStore().save("\(keys.privateKey.rawRepresentation.base64URL).\(keys.auth.base64URL)", account: account)
        return keys
    }

    /// The plain text of one `aes128gcm` message holding a single record, or nil when it was not meant for these keys.
    func decrypt(_ message: Data) -> Data? {
        let bytes = [UInt8](message)
        // salt (16), record size (4), key length (1), the sender's public key, then the record.
        guard bytes.count > 21 else { return nil }
        let salt = Data(bytes[0 ..< 16])
        let keyEnd = 21 + Int(bytes[20])
        guard bytes.count > keyEnd + 16 else { return nil }
        let senderKey = Data(bytes[21 ..< keyEnd])
        guard let sender = try? P256.KeyAgreement.PublicKey(x963Representation: senderKey),
              let shared = try? privateKey.sharedSecretFromKeyAgreement(with: sender)
        else { return nil }

        let info = Data("WebPush: info\0".utf8) + privateKey.publicKey.x963Representation + senderKey
        let input = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: auth, sharedInfo: info, outputByteCount: 32)
        func derive(_ label: String, _ count: Int) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: input, salt: salt, info: Data("Content-Encoding: \(label)\0".utf8), outputByteCount: count)
        }
        let nonce = derive("nonce", 12).withUnsafeBytes { Data($0) }
        guard let box = try? AES.GCM.SealedBox(combined: nonce + Data(bytes[keyEnd...])),
              var plain = try? AES.GCM.open(box, using: derive("aes128gcm", 16))
        else { return nil }
        // The text ends at the delimiter; zero padding follows it.
        while plain.last == 0 { plain.removeLast() }
        guard plain.popLast() == 2 else { return nil }
        return plain
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL text: String) {
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        value += String(repeating: "=", count: (4 - value.count % 4) % 4)
        self.init(base64Encoded: value)
    }
}

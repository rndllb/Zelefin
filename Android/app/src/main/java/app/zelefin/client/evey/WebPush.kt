package app.zelefin.client.evey

import java.math.BigInteger
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.PrivateKey
import java.security.PublicKey
import java.security.SecureRandom
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.security.spec.PKCS8EncodedKeySpec
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * This phone's half of Web Push (RFC 8291, iOS `WebPush.swift`). Evey encrypts each alert to [publicPoint], and only
 * [privateKey], which never leaves the phone, can read it.
 */
class WebPushKeys(val privateKey: PrivateKey, val publicPoint: ByteArray, val auth: ByteArray) {
    val p256dh: String get() = encode(publicPoint)
    val authText: String get() = encode(auth)

    /** For storage: private key, public key, secret. */
    fun serialized(): String = listOf(privateKey.encoded, publicPoint, auth).joinToString(".") { encode(it) }

    /** The plain text of one `aes128gcm` message holding a single record, or null when it was not meant for these keys. */
    fun decrypt(message: ByteArray): ByteArray? = runCatching {
        // salt (16), record size (4), key length (1), the sender's public key, then the record.
        val salt = message.copyOfRange(0, 16)
        val keyEnd = 21 + (message[20].toInt() and 0xff)
        val senderPoint = message.copyOfRange(21, keyEnd)
        val shared = KeyAgreement.getInstance("ECDH").run {
            init(privateKey)
            doPhase(publicKey(senderPoint), true)
            generateSecret()
        }
        val input = hkdf(auth, shared, "WebPush: info\u0000".toByteArray() + publicPoint + senderPoint, 32)
        val key = hkdf(salt, input, "Content-Encoding: aes128gcm\u0000".toByteArray(), 16)
        val nonce = hkdf(salt, input, "Content-Encoding: nonce\u0000".toByteArray(), 12)
        val plain = Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
            doFinal(message, keyEnd, message.size - keyEnd)
        }
        // The text ends at the delimiter; zero padding follows it.
        val delimiter = plain.indexOfLast { it.toInt() != 0 }
        if (delimiter < 0 || plain[delimiter].toInt() != 2) null else plain.copyOf(delimiter)
    }.getOrNull()

    companion object {
        fun encode(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
        fun decode(text: String): ByteArray = Base64.getUrlDecoder().decode(text)

        fun create(): WebPushKeys {
            val pair = KeyPairGenerator.getInstance("EC").run {
                initialize(ECGenParameterSpec("secp256r1"))
                generateKeyPair()
            }
            val w = (pair.public as ECPublicKey).w
            val point = byteArrayOf(4) + fixed(w.affineX) + fixed(w.affineY)
            return WebPushKeys(pair.private, point, ByteArray(16).also { SecureRandom().nextBytes(it) })
        }

        fun parse(text: String): WebPushKeys? = runCatching {
            val (key, point, auth) = text.split(".").map(::decode)
            WebPushKeys(KeyFactory.getInstance("EC").generatePrivate(PKCS8EncodedKeySpec(key)), point, auth)
        }.getOrNull()

        /** A coordinate as exactly 32 bytes. */
        private fun fixed(value: BigInteger): ByteArray {
            val bytes = value.toByteArray().takeLast(32).toByteArray()
            return ByteArray(32 - bytes.size) + bytes
        }

        private fun publicKey(point: ByteArray): PublicKey {
            require(point.size == 65 && point[0].toInt() == 4)
            val curve = AlgorithmParameters.getInstance("EC").run {
                init(ECGenParameterSpec("secp256r1"))
                getParameterSpec(ECParameterSpec::class.java)
            }
            val w = ECPoint(BigInteger(1, point.copyOfRange(1, 33)), BigInteger(1, point.copyOfRange(33, 65)))
            return KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(w, curve))
        }

        /** HKDF-SHA256, one block: every output here is 32 bytes or less. */
        private fun hkdf(salt: ByteArray, input: ByteArray, info: ByteArray, length: Int): ByteArray {
            fun mac(key: ByteArray, data: ByteArray) = Mac.getInstance("HmacSHA256").run {
                init(SecretKeySpec(key, "HmacSHA256"))
                doFinal(data)
            }
            return mac(mac(salt, input), info + byteArrayOf(1)).copyOf(length)
        }
    }
}

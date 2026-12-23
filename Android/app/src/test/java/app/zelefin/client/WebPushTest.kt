package app.zelefin.client

import app.zelefin.client.evey.WebPushKeys
import java.math.BigInteger
import java.security.AlgorithmParameters
import java.security.KeyFactory
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECParameterSpec
import java.security.spec.ECPrivateKeySpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The example message of RFC 8291, section 5. */
class WebPushTest {
    private val body = WebPushKeys.decode(
        "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_" +
            "yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN",
    )

    private fun keys(): WebPushKeys {
        val curve = AlgorithmParameters.getInstance("EC").run {
            init(ECGenParameterSpec("secp256r1"))
            getParameterSpec(ECParameterSpec::class.java)
        }
        val scalar = BigInteger(1, WebPushKeys.decode("q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94"))
        return WebPushKeys(
            KeyFactory.getInstance("EC").generatePrivate(ECPrivateKeySpec(scalar, curve)),
            WebPushKeys.decode("BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"),
            WebPushKeys.decode("BTBZMqHH6r4Tts7J_aSIgg"),
        )
    }

    @Test
    fun decryptsThePublishedExample() {
        assertEquals("When I grow up, I want to be a watermelon", keys().decrypt(body)?.decodeToString())
    }

    @Test
    fun refusesATamperedOrShortMessage() {
        assertNull(keys().decrypt(body.copyOf().also { it[it.size - 1] = (it.last().toInt() xor 1).toByte() }))
        assertNull(keys().decrypt(byteArrayOf(1, 2, 3)))
    }

    @Test
    fun storedKeysReadBack() {
        val made = WebPushKeys.create()
        val read = WebPushKeys.parse(made.serialized())!!
        assertEquals(made.p256dh, read.p256dh)
        assertEquals(made.authText, read.authText)
    }
}

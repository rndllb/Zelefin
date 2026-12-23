package app.zelefin.client.push

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class ZelefinMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        ZelefinPush.didReceiveToken(applicationContext, token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        message.data["wp"]?.let {
            showEvey(it)
            return
        }
        val inbound = app.zelefin.client.session.SessionDisplayMessage.fromPush(
            message.data,
            message.notification?.title,
            message.notification?.body,
        )
        if (inbound != null) {
            app.zelefin.client.session.SessionMessageCenter.present(applicationContext, inbound, fromPush = true)
            return
        }
        if (!ZelefinPush.isEnabled(applicationContext)) return
        ZelefinPush.show(
            applicationContext,
            message.data,
            message.notification?.title,
            message.notification?.body,
        )
    }

    /** An Evey alert arrives encrypted to this phone, and is read here. */
    private fun showEvey(text: String) {
        if (!ZelefinPush.isEnabled(applicationContext)) return
        val plain = runCatching { java.util.Base64.getDecoder().decode(text) }.getOrNull()
            ?.let { app.zelefin.client.evey.EveyPush.keys(applicationContext)?.decrypt(it) }
        val alert = plain?.let { runCatching { kotlinx.serialization.json.Json.parseToJsonElement(it.decodeToString()) as? kotlinx.serialization.json.JsonObject }.getOrNull() }
        fun field(name: String) = (alert?.get(name) as? kotlinx.serialization.json.JsonPrimitive)?.content
        val title = field("title") ?: "Zelefin"
        val body = field("body") ?: "New notification"
        ZelefinPush.show(applicationContext, mapOf("title" to title, "body" to body), title, body)
    }
}

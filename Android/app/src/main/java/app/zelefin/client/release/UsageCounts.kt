package app.zelefin.client.release

import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.zelefin.client.BuildConfig
import app.zelefin.client.ZelefinLog
import app.zelefin.client.ui.isLargeScreen
import app.zelefin.client.ui.isTelevision
import java.time.LocalDate
import java.time.ZoneOffset
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** What this device still has to report: sessions, and whether it was already counted today, this month, or ever. */
internal data class UsageTally(val sessions: Int, val day: Boolean, val month: Boolean, val isNew: Boolean) {
    companion object {
        /** [lastCounted] is the last day a report got through, or null when none ever has. */
        fun of(sessions: Int, lastCounted: LocalDate?, today: LocalDate) = UsageTally(
            sessions = sessions.coerceIn(0, 50),
            day = lastCounted != today,
            month = lastCounted == null || lastCounted.withDayOfMonth(1) != today.withDayOfMonth(1),
            isNew = lastCounted == null,
        )
    }
}

/**
 * Anonymous usage counts for zelefin.app: how often the app is opened, on which device models, Android
 * versions and Zelefin versions. No ID is made or sent. The device itself works out whether this is its
 * first report of the day or month, so people can be counted without being told apart.
 */
object UsageCounts {
    private const val ENABLED = "enabled"
    private const val SESSIONS = "sessions"
    private const val LAST_COUNTED = "lastCounted"
    private const val LAST_ACTIVE = "lastActive"
    /** Coming back within this time continues the same session. */
    private const val SESSION_GAP = 30 * 60 * 1000L

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO.limitedParallelism(1))
    private fun prefs(context: Context): SharedPreferences =
        context.applicationContext.getSharedPreferences("zelefin.usage", Context.MODE_PRIVATE)

    /** On unless the user turns it off in Settings → About. */
    var enabled by mutableStateOf(true)
        private set

    /** Test copies aren't counted, unless one is built to test the counting itself. */
    val isActive: Boolean get() = BuildConfig.USAGE_URL.isNotEmpty()

    fun load(context: Context) {
        enabled = prefs(context).getBoolean(ENABLED, true)
    }

    fun setEnabled(context: Context, on: Boolean) {
        enabled = on
        prefs(context).edit().putBoolean(ENABLED, on).apply { if (!on) remove(SESSIONS) }.apply()
        if (on) send(context)
    }

    fun appOpened(context: Context) {
        if (!isActive || !enabled) return
        val prefs = prefs(context)
        val away = System.currentTimeMillis() - prefs.getLong(LAST_ACTIVE, 0)
        if (away in 0 until SESSION_GAP) return
        prefs.edit().putInt(SESSIONS, prefs.getInt(SESSIONS, 0) + 1).putLong(LAST_ACTIVE, System.currentTimeMillis()).apply()
        send(context)
    }

    fun appClosed(context: Context) {
        if (isActive && enabled) prefs(context).edit().putLong(LAST_ACTIVE, System.currentTimeMillis()).apply()
    }

    private fun send(context: Context) {
        if (!isActive || !enabled) return
        val app = context.applicationContext
        scope.launch {
            val prefs = prefs(app)
            val today = LocalDate.now(ZoneOffset.UTC)
            val last = prefs.getString(LAST_COUNTED, null)?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
            val tally = UsageTally.of(prefs.getInt(SESSIONS, 0), last, today)
            if (tally.sessions == 0) return@launch
            val body = report(tally, kind(app.resources.configuration)).toString()
            runCatching {
                val request = Request.Builder().url(BuildConfig.USAGE_URL).header("User-Agent", "Zelefin")
                    .post(body.toRequestBody("application/json".toMediaType())).build()
                releaseHttp.newCall(request).execute().use { check(it.isSuccessful) { "Answered ${it.code}" } }
            }.onSuccess {
                // Anything opened while this was on its way stays for the next report.
                prefs.edit().putString(LAST_COUNTED, today.toString())
                    .putInt(SESSIONS, (prefs.getInt(SESSIONS, 0) - tally.sessions).coerceAtLeast(0)).apply()
            }.onFailure { ZelefinLog.info("Usage", "Not sent, will try next time: ${it.message}") }
        }
    }

    internal fun report(tally: UsageTally, kind: String) = buildJsonObject {
        put("sessions", JsonPrimitive(tally.sessions))
        put("day", JsonPrimitive(tally.day))
        put("month", JsonPrimitive(tally.month))
        put("new", JsonPrimitive(tally.isNew))
        put("device", JsonPrimitive(deviceName(Build.MANUFACTURER.orEmpty(), Build.MODEL.orEmpty())))
        put("kind", JsonPrimitive(kind))
        put("android", JsonPrimitive(Build.VERSION.RELEASE.orEmpty()))
        put("app", JsonPrimitive("${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"))
    }

    /** "samsung" + "SM-S938B" → "Samsung SM-S938B", without repeating a maker the model already names. */
    internal fun deviceName(maker: String, model: String): String {
        val name = if (model.startsWith(maker, ignoreCase = true)) model else "$maker $model"
        return name.trim().replaceFirstChar { it.uppercase() }.take(60).ifEmpty { "Unknown" }
    }

    private fun kind(configuration: Configuration) = when {
        configuration.isTelevision() -> "TV"
        configuration.isLargeScreen() -> "Tablet"
        else -> "Phone"
    }
}

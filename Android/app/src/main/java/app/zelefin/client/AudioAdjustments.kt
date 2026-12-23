package app.zelefin.client

import android.content.Context
import kotlin.math.roundToInt

/** Sound fixes for the MPV player: lining audio up with the picture, and taming loud scenes. */
object AudioAdjustments {
    const val DELAY_STEP = 0.05
    private const val DELAY_KEY = "zelefin.audio.delay"
    private const val REDUCE_LOUD_KEY = "zelefin.audio.reduce-loud"

    private fun prefs(context: Context) = context.getSharedPreferences(PlaybackPreferences.NAME, Context.MODE_PRIVATE)

    fun snapped(seconds: Double): Double = ((seconds / DELAY_STEP).roundToInt() * DELAY_STEP).coerceIn(-2.0, 2.0)

    fun delay(context: Context): Double = snapped(prefs(context).getFloat(DELAY_KEY, 0f).toDouble())

    fun setDelay(context: Context, seconds: Double) =
        prefs(context).edit().putFloat(DELAY_KEY, snapped(seconds).toFloat()).apply()

    /** Dolby's own dynamic range compression, so it only changes Dolby Digital and Digital Plus audio. */
    fun reducesLoudSounds(context: Context): Boolean = prefs(context).getBoolean(REDUCE_LOUD_KEY, false)

    fun setReducesLoudSounds(context: Context, on: Boolean) = prefs(context).edit().putBoolean(REDUCE_LOUD_KEY, on).apply()

    fun delayTitle(seconds: Double): String {
        val value = snapped(seconds)
        if (value == 0.0) return "In sync"
        return String.format(java.util.Locale.US, "%.2f s %s", kotlin.math.abs(value), if (value > 0) "later" else "earlier")
    }
}

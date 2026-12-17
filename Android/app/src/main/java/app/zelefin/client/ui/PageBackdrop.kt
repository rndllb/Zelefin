package app.zelefin.client.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.draw.blur

/** Optional setting: pages sit on a soft, blurred gradient of the accent color instead of flat black. */
object PageBackdropPreferences {
    // A new key: the old "page-backdrops" belonged to the picture backgrounds, and a saved "off" there would
    // otherwise switch the accent background off before anyone had seen it.
    private const val KEY = "accent-background"

    var enabled by mutableStateOf(true)
        private set

    fun load(context: Context) {
        enabled = prefs(context).getBoolean(KEY, true)
    }

    fun setEnabled(context: Context, on: Boolean) {
        enabled = on
        prefs(context).edit().putBoolean(KEY, on).apply()
    }
}

private class AccentPool(val x: Float, val y: Float, val radius: Float, val strength: Float)

/** Rolled once per launch, so the background is different each time but holds still between pages. One per quadrant. */
private val accentPools: List<AccentPool> by lazy {
    val strengths = listOf(0.6f, 0.48f, 0.36f, 0.26f).shuffled()
    fun random() = kotlin.random.Random.nextFloat()
    List(4) { i -> AccentPool((i % 2) * 0.5f + random() * 0.5f, (i / 2) * 0.5f + random() * 0.5f, 0.4f + random() * 0.25f, strengths[i]) }
}

/** Randomly placed pools of the accent color, blurred, frosted and dimmed. Nothing when the setting is off. */
@Composable
fun PageBackdropLayer() {
    if (!PageBackdropPreferences.enabled) return
    val accent = AccentPreferences.color
    Box(Modifier.fillMaxSize().background(ZelefinBlack)) {
        // Blur needs Android 12; older phones get the gradients alone, which are already soft.
        Box(
            Modifier.fillMaxSize().blur(46.dp).drawBehind {
                val side = maxOf(size.width, size.height)
                accentPools.forEach { pool ->
                    drawRect(
                        Brush.radialGradient(
                            listOf(accent.copy(alpha = pool.strength), accent.copy(alpha = 0f)),
                            center = Offset(size.width * pool.x, size.height * pool.y),
                            radius = side * pool.radius,
                        ),
                    )
                }
            },
        )
        // The frosting: iOS lays .ultraThinMaterial at 70% over the blur, a dark gray veil that lifts the black and mutes
        // the glow, then an even dim.
        Box(Modifier.fillMaxSize().background(Color(0xFF3A3A3C).copy(alpha = 0.18f)))
        Box(Modifier.fillMaxSize().background(ZelefinBlack.copy(alpha = 0.3f)))
    }
}

/** The usual black page, unless the accent background is on and [PageBackdropLayer] supplies it. */
fun Modifier.pageSurface(): Modifier = if (PageBackdropPreferences.enabled) this else background(ZelefinBlack)

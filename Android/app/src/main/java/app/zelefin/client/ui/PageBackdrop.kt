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
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale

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

/** Optional setting: a title page sits on a blurred copy of that movie or show's backdrop. */
object TitlePageBackdropPreferences {
    private const val KEY = "title-page-backdrop"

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

/** Optional setting: Home sits on a blurred copy of the featured title. Separate from title pages. */
object HomeArtworkBackdropPreferences {
    private const val KEY = "home-artwork-backdrop"

    var enabled by mutableStateOf(false)
        private set

    fun load(context: Context) {
        enabled = prefs(context).getBoolean(KEY, false)
    }

    fun setEnabled(context: Context, on: Boolean) {
        enabled = on
        prefs(context).edit().putBoolean(KEY, on).apply()
    }
}

/** Home starts off and title pages start on, including existing installs, until the user changes either switch. */
fun applyArtworkBackdropDefaults(context: Context) {
    val prefs = prefs(context)
    if (prefs.getBoolean("artwork-backdrop-defaults", false)) return
    prefs.edit()
        .putBoolean("home-artwork-backdrop", false)
        .putBoolean("title-page-backdrop", true)
        .putBoolean("artwork-backdrop-defaults", true)
        .apply()
}

/** Extra artwork drawn below the hero so the fade can finish over the page. */
val TitleHeroBlendOverflow = 108.dp

/** Last stop of a title-page hero fade when the blurred backdrop is off. */
fun titlePageHeroEnd(): Color = Color.Black

/** Reveals a blurred copy of the hero only toward the bottom. */
fun Modifier.titleHeroBlurReveal(enabled: Boolean = TitlePageBackdropPreferences.enabled): Modifier {
    if (!enabled) return this
    return this
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
        .drawWithContent {
            drawContent()
            drawRect(
                brush = Brush.verticalGradient(
                    0.42f to Color.Transparent,
                    0.70f to Color.Black.copy(alpha = 0.9f),
                    1f to Color.Black,
                ),
                blendMode = BlendMode.DstIn,
            )
        }
}

/** Fades the sharp hero out at the bottom so the blurred page backdrop shows through. */
fun Modifier.titleHeroArtworkBlend(enabled: Boolean = TitlePageBackdropPreferences.enabled): Modifier {
    if (!enabled) return this
    return this
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
        .drawWithContent {
            drawContent()
            drawRect(
                brush = Brush.verticalGradient(
                    0.46f to Color.Black,
                    0.70f to Color.Black.copy(alpha = 0.62f),
                    0.88f to Color.Black.copy(alpha = 0.22f),
                    1f to Color.Transparent,
                ),
                blendMode = BlendMode.DstIn,
            )
        }
}

/** Full-page blurred artwork for a movie, show, or Discover title. Off leaves the usual black page. */
@Composable
fun TitlePageBackdropLayer(urls: List<String>, enabled: Boolean = TitlePageBackdropPreferences.enabled) {
    Box(Modifier.fillMaxSize().background(Color.Black).clipToBounds()) {
        if (enabled && urls.any { it.isNotBlank() }) {
            CachedArtwork(
                urls = urls,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                crossfade = true,
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        scaleX = 1.14f
                        scaleY = 1.14f
                    }
                    .blur(48.dp),
            )
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.52f)))
        }
    }
}

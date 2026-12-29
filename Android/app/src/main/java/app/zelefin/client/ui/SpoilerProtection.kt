package app.zelefin.client.ui

import android.os.Build
import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.draw
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.zelefin.client.R
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind
import androidx.compose.ui.platform.LocalDensity
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

/**
 * Hides the picture and description of episodes not started yet, so they can't give the story away.
 * The first episode of a show nobody has started stays visible.
 */
internal fun hidesSpoilers(item: MediaItem): Boolean =
    PosterBadgePreferences.hidesSpoilers && item.kind == MediaKind.Episode && !item.isWatched && item.playbackPosition <= 0 && !item.isUnreleasedEpisode &&
        !UnstartedShows.opensWith(item)

/**
 * Which shows haven't been started, and the episode each one opens with. A show's page hands over its
 * episodes; a card anywhere else looks its show up. Main thread only.
 */
internal object UnstartedShows {
    /** Show id to its opening episode's id, or "" once the show has been started. */
    private var openers by mutableStateOf(emptyMap<String, String>())
    private val lookups = mutableMapOf<String, Job>()
    private var load: (suspend (String) -> List<MediaItem>)? = null
    private var scope: CoroutineScope? = null

    fun use(scope: CoroutineScope, load: (suspend (String) -> List<MediaItem>)?) {
        this.scope = scope
        this.load = load
        lookups.values.forEach { it.cancel() }
        lookups.clear()
        openers = emptyMap()
    }

    fun opensWith(episode: MediaItem): Boolean = episode.seriesDetailItemId?.let { openers[it] == episode.id } == true

    /** [episodes] must be the whole show: a part of it could name the wrong first episode. */
    fun record(show: String, episodes: List<MediaItem>) {
        if (episodes.isEmpty()) return
        val id = keyFor(show, episodes)
        lookups.remove(id)?.cancel()
        store(id, episodes)
    }

    /** A cached list may be older than what is already known. */
    fun recordCached(show: String, episodes: List<MediaItem>) {
        if (episodes.isEmpty()) return
        val id = keyFor(show, episodes)
        if (id !in openers) store(id, episodes)
    }

    fun noteStarted(item: MediaItem) {
        val id = showOf(item) ?: return
        if (item.isYouTube) return
        lookups.remove(id)?.cancel()
        if (openers[id] != "") openers = openers + (id to "")
    }

    fun noteUnwatched(item: MediaItem) {
        val id = showOf(item) ?: return
        if (id in openers) refresh(id)
    }

    fun needsLookup(episode: MediaItem): Boolean {
        if (episode.isYouTube || (episode.episodeIndex ?: 1) > 1) return false
        val id = episode.seriesDetailItemId ?: return false
        return id !in openers
    }

    fun lookUp(episode: MediaItem) {
        val id = episode.seriesDetailItemId ?: return
        if (needsLookup(episode) && lookups[id]?.isActive != true) refresh(id)
    }

    private fun refresh(id: String) {
        val load = load ?: return
        val scope = scope ?: return
        lookups[id]?.cancel()
        val job = scope.launch {
            val episodes = try {
                load(id)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                null
            }
            ensureActive()
            lookups.remove(id)
            if (episodes != null) store(id, episodes)
        }
        if (job.isActive) lookups[id] = job
    }

    private fun store(id: String, episodes: List<MediaItem>) {
        openers = openers + (id to (MediaItem.openingEpisodeOfUnstartedShow(episodes)?.id ?: ""))
    }

    private fun keyFor(show: String, episodes: List<MediaItem>): String =
        episodes.firstNotNullOfOrNull { it.seriesDetailItemId } ?: show

    private fun showOf(item: MediaItem): String? = if (item.kind == MediaKind.Series) item.id else item.seriesDetailItemId
}

/** Session-only reveals. Leaving the app covers the episode again. */
internal object SpoilerReveal {
    var ids by mutableStateOf(setOf<String>())
        private set
    var pending by mutableStateOf(setOf<String>())
        private set

    fun isRevealed(id: String): Boolean = id in ids
    fun isPending(id: String): Boolean = id in pending

    fun revealNow(id: String) {
        pending = pending - id
        ids = ids + id
    }

    fun begin(id: String) {
        if (id in ids || id in pending) return
        pending = pending + id
    }

    fun finish(id: String) {
        pending = pending - id
        ids = ids + id
    }
}

@Composable
internal fun spoilersConcealed(item: MediaItem): Boolean {
    // Read the reveal sets so a tap recomposes every cover for this episode.
    val revealed = SpoilerReveal.ids
    val pending = SpoilerReveal.pending
    val lookup = hidesSpoilers(item) && UnstartedShows.needsLookup(item)
    if (lookup) LaunchedEffect(item.id) { UnstartedShows.lookUp(item) }
    return hidesSpoilers(item) && item.id !in revealed && (item.id in pending || item.id !in pending)
}

/** Returns true when this activation uncovered a spoiler instead of doing the normal action. */
@Composable
internal fun rememberSpoilerReveal(): (MediaItem) -> Boolean {
    val context = LocalContext.current
    val reduceMotion = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    return { item ->
        when {
            !hidesSpoilers(item) || SpoilerReveal.isRevealed(item.id) -> false
            SpoilerReveal.isPending(item.id) -> true
            reduceMotion -> {
                SpoilerReveal.revealNow(item.id)
                true
            }
            else -> {
                SpoilerReveal.begin(item.id)
                true
            }
        }
    }
}

internal fun spoilerSafeOverview(item: MediaItem): String? =
    if (hidesSpoilers(item) && item.id !in SpoilerReveal.ids && !item.overview.isNullOrBlank()) {
        "Hidden until you watch it."
    } else {
        item.overview
    }

/** Blur needs Android 12; older versions fade the still almost out instead. */
@Composable
internal fun Modifier.spoilerBlur(item: MediaItem): Modifier {
    val concealed = spoilersConcealed(item)
    val pending = item.id in SpoilerReveal.pending
    val progress = remember(item.id) { Animatable(0f) }
    LaunchedEffect(pending) {
        if (!pending) {
            progress.snapTo(0f)
            return@LaunchedEffect
        }
        progress.snapTo(0f)
        progress.animateTo(1f, tween(460, easing = LinearEasing))
    }
    val cover = when {
        !concealed -> 0f
        pending -> 1f - progress.value
        else -> 1f
    }
    return when {
        cover <= 0f -> this
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> blur((24f * cover).dp)
        else -> alpha(0.06f + 0.94f * (1f - cover))
    }
}

@Composable
internal fun SpoilerPictureCover(item: MediaItem, modifier: Modifier = Modifier) {
    if (!spoilersConcealed(item)) return
    SpoilerCover(item = item, picture = true, interactive = false, modifier = modifier.fillMaxSize())
}

@Composable
internal fun SpoilerOverview(
    item: MediaItem,
    modifier: Modifier = Modifier,
    interactive: Boolean = true,
    visible: @Composable () -> Unit,
) {
    if (spoilersConcealed(item) && !item.overview.isNullOrBlank()) {
        SpoilerTextCover(item = item, interactive = interactive, modifier = modifier, visible = visible)
    } else {
        visible()
    }
}

/** Threads text spoiler: glitter follows the words. The poster cover stays separate. */
@Composable
private fun SpoilerTextCover(
    item: MediaItem,
    interactive: Boolean,
    modifier: Modifier,
    visible: @Composable () -> Unit,
) {
    val context = LocalContext.current
    val reduceMotion = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    val pending = item.id in SpoilerReveal.pending
    val scatter = remember(item.id) { Animatable(0f) }
    LaunchedEffect(pending, reduceMotion) {
        if (!pending) {
            scatter.snapTo(0f)
            return@LaunchedEffect
        }
        if (reduceMotion) {
            SpoilerReveal.finish(item.id)
            return@LaunchedEffect
        }
        scatter.snapTo(0f)
        scatter.animateTo(1f, tween(460, easing = LinearEasing))
        SpoilerReveal.finish(item.id)
    }
    var time by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(reduceMotion) {
        if (reduceMotion) return@LaunchedEffect
        while (true) {
            withFrameNanos { nanos -> time = nanos / 1_000_000_000f }
        }
    }
    val label = stringResource(R.string.spoiler_label)
    val reveal = stringResource(R.string.spoiler_reveal)
    val density = LocalDensity.current.density
    val particles = remember(item.id, density) { spoilerParticles(item.id, 2400, density, text = true) }
    val mask = remember(item.id) { SpoilerTextMask() }
    Box(
        modifier
            .then(
                if (interactive) {
                    Modifier.clickable(role = Role.Button, onClickLabel = reveal) {
                        if (reduceMotion) SpoilerReveal.revealNow(item.id) else SpoilerReveal.begin(item.id)
                    }
                } else {
                    Modifier
                },
            )
            .semantics { contentDescription = "$label. $reveal" },
    ) {
        val reveal = if (pending) (scatter.value / 0.6f).coerceIn(0f, 1f) else 0f
        Box(Modifier.alpha(reveal)) { visible() }
        Box(
            Modifier
                .matchParentSize()
                .then(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        Modifier.blur(if (pending) 6.dp else 2.5.dp)
                    } else {
                        Modifier
                    },
                )
                .drawWithContent {
                    val width = size.width.toInt().coerceAtLeast(1)
                    val height = size.height.toInt().coerceAtLeast(1)
                    val image = ImageBitmap(width, height)
                    draw(this, layoutDirection, Canvas(image), size) {
                        this@drawWithContent.drawContent()
                    }
                    mask.image = image
                },
        ) {
            // Stack the description so gray copy still masks as a solid word cloud.
            Box { visible() }
            Box { visible() }
            Box(Modifier.alpha(0.85f)) { visible() }
        }
        Canvas(Modifier.matchParentSize()) {
            val t = if (reduceMotion) 0f else time
            val out = scatter.value
            val fade = 1f - out
            val areaDp = (size.width / density) * (size.height / density)
            val count = (areaDp / 1.15f).toInt().coerceIn(160, particles.size)
            val image = mask.image
            val masked = image != null
            if (masked) {
                drawContext.canvas.saveLayer(
                    Rect(0f, 0f, size.width, size.height),
                    Paint(),
                )
            }
            particles.take(count).forEach { particle ->
                val dx = sin((t * particle.speed + particle.phase).toDouble()).toFloat() * particle.drift
                val dy = cos((t * particle.speed * 0.88f + particle.phase * 1.3f).toDouble()).toFloat() * particle.drift
                // Loosen off the letters. Do not burst across the text box.
                val spread = 5.5f * density * out
                val x = particle.x * size.width + dx + cos(particle.phase.toDouble()).toFloat() * spread
                val y = particle.y * size.height + dy + sin((particle.phase * 1.3f).toDouble()).toFloat() * spread
                val twinkle = 0.25f + 0.75f * (0.5f + 0.5f * sin((t * particle.speed + particle.phase).toDouble()).toFloat())
                drawCircle(Color.White.copy(alpha = particle.bright * twinkle * fade), radius = particle.radius, center = Offset(x, y))
            }
            if (image != null && masked) {
                drawImage(
                    image = image,
                    dstSize = IntSize(size.width.toInt(), size.height.toInt()),
                    blendMode = BlendMode.DstIn,
                )
                drawContext.canvas.restore()
            }
        }
    }
}

@Composable
private fun SpoilerCover(
    item: MediaItem,
    picture: Boolean,
    interactive: Boolean,
    modifier: Modifier,
) {
    val context = LocalContext.current
    val reduceMotion = remember(context) {
        Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
    val pending = item.id in SpoilerReveal.pending
    val scatter = remember(item.id) { Animatable(0f) }
    LaunchedEffect(pending, reduceMotion) {
        if (!pending) {
            scatter.snapTo(0f)
            return@LaunchedEffect
        }
        if (reduceMotion) {
            SpoilerReveal.finish(item.id)
            return@LaunchedEffect
        }
        scatter.snapTo(0f)
        scatter.animateTo(1f, tween(460, easing = LinearEasing))
        SpoilerReveal.finish(item.id)
    }
    var time by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(reduceMotion) {
        if (reduceMotion) return@LaunchedEffect
        while (true) {
            withFrameNanos { nanos -> time = nanos / 1_000_000_000f }
        }
    }
    val label = stringResource(R.string.spoiler_label)
    val reveal = stringResource(R.string.spoiler_reveal)
    val density = LocalDensity.current.density
    val particles = remember(item.id, picture, density) {
        spoilerParticles(item.id, if (picture) 1100 else 720, density)
    }
    Box(
        modifier
            .clip(RoundedCornerShape(if (picture) 0.dp else 8.dp))
            .background(
                if (picture) Color.Black.copy(alpha = 0.18f * (1f - scatter.value))
                else Color.Black.copy(alpha = 0.42f),
            )
            .then(
                if (interactive) {
                    Modifier.clickable(role = Role.Button, onClickLabel = reveal) {
                        if (reduceMotion) SpoilerReveal.revealNow(item.id) else SpoilerReveal.begin(item.id)
                    }
                } else {
                    Modifier
                },
            )
            .semantics { contentDescription = "$label. $reveal" },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val t = if (reduceMotion) 0f else time
            val out = scatter.value
            val fade = 1f - out
            val areaDp = (size.width / density) * (size.height / density)
            val count = if (picture) {
                (areaDp / 12f).toInt().coerceIn(180, particles.size)
            } else {
                (areaDp / 8f).toInt().coerceIn(90, particles.size)
            }
            particles.take(count).forEach { particle ->
                val dx = sin((t * particle.speed + particle.phase).toDouble()).toFloat() * particle.drift
                val dy = cos((t * particle.speed * 0.88f + particle.phase * 1.3f).toDouble()).toFloat() * particle.drift
                // Loosen and fade inside the poster, the same way the description glitter dissolves.
                val spread = 5.5f * density * out
                val x = particle.x * size.width + dx + cos(particle.phase.toDouble()).toFloat() * spread
                val y = particle.y * size.height + dy + sin((particle.phase * 1.3f).toDouble()).toFloat() * spread
                val twinkle = 0.25f + 0.75f * (0.5f + 0.5f * sin((t * particle.speed + particle.phase).toDouble()).toFloat())
                val alpha = particle.bright * twinkle * fade
                drawCircle(Color.White.copy(alpha = alpha), radius = particle.radius, center = Offset(x, y))
            }
        }
        Text(
            label,
            color = Color.White,
            fontFamily = ZelefinFont,
            fontWeight = FontWeight.SemiBold,
            fontSize = if (picture) 12.sp else 11.sp,
            modifier = Modifier
                .alpha(1f - scatter.value)
                .background(Color.Black.copy(alpha = 0.55f), RoundedCornerShape(50))
                .border(0.5.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(50))
                .padding(horizontal = if (picture) 10.dp else 8.dp, vertical = if (picture) 5.dp else 3.dp),
        )
    }
}

private class SpoilerTextMask {
    var image: ImageBitmap? = null
}

private data class SpoilerParticle(
    val x: Float,
    val y: Float,
    val radius: Float,
    val phase: Float,
    val speed: Float,
    val drift: Float,
    val bright: Float,
)

private fun spoilerParticles(seed: String, count: Int, density: Float, text: Boolean = false): List<SpoilerParticle> {
    var state = seed.fold(1_469_598_103_934_665_603UL) { hash, ch ->
        (hash xor ch.code.toULong()) * 1_099_511_628_211UL
    }
    if (state == 0UL) state = 0x9E3779B97F4A7C15UL
    fun next(): Float {
        state = state xor (state shl 13)
        state = state xor (state shr 7)
        state = state xor (state shl 17)
        return (state % 10_000UL).toFloat() / 10_000f
    }
    return List(count) {
        SpoilerParticle(
            x = next(),
            y = next(),
            radius = (if (text) 0.42f + next() * 0.62f else 0.28f + next() * 0.36f) * density,
            phase = next() * 6.28f,
            speed = 4.2f + next() * 5.4f,
            drift = (if (text) 0.45f + next() * 0.85f else 2.4f + next() * 3.6f) * density,
            bright = 0.35f + next() * 0.65f,
        )
    }
}

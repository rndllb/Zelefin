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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.graphics.drawable.toBitmap
import app.zelefin.client.ZelefinUiState
import app.zelefin.core.ArtworkUrls
import coil.compose.AsyncImage
import coil.imageLoader
import coil.request.CachePolicy
import coil.request.ImageRequest
import coil.request.SuccessResult
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext

/** Optional setting: pages sit on a soft, frosted picture from the user's own library instead of flat black. */
object PageBackdropPreferences {
    private const val KEY = "page-backdrops"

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

/**
 * Finds one library picture whose colour really is the accent's, for every page to share. Mirrors iOS
 * `PageBackdropStore`: a picture only qualifies when a good share of its colour sits in a band around the accent's
 * hue; if none do, pages stay plain. The winner is remembered per accent, so it never changes between launches.
 */
object PageBackdropStore {
    class Candidate(val id: String, val url: String, val histogram: DoubleArray, val weight: Double)

    private const val BINS = 24
    private const val MAX_CANDIDATES = 400
    private const val REQUIRED_DOMINANCE = 0.40
    private const val EXCELLENT_DOMINANCE = 0.6
    private const val HUE_WINDOW = 0.10
    private const val CLASH_DISTANCE = 0.22
    private const val MAX_CLASH = 0.3

    /** Bumped whenever the shared picture may have changed, so [PageBackdropLayer] re-reads it. */
    var revision by mutableStateOf(0)
        private set

    private var userKey: String? = null
    private var preparing = false
    private var analysedEverything = false
    private var candidates: List<Candidate> = emptyList()
    private var resolvedHex = ""
    private var resolved: Candidate? = null
    private var latestHex = ""

    fun noteAccent(accent: Color) {
        latestHex = AccentPreferences.hexFrom(accent)
    }

    suspend fun prepare(context: Context, state: ZelefinUiState) {
        val session = state.session ?: return
        val key = "${session.serverUrl}|${session.userId}"
        if (key != userKey) {
            userKey = key
            candidates = emptyList()
            resolved = null
            resolvedHex = ""
            analysedEverything = false
        }
        if (preparing || analysedEverything) return
        if (resolved != null && resolvedHex == latestHex) return
        if (saved(context, latestHex) != null) {
            resolvedHex = ""
            revision++
            return
        }
        val seen = candidates.map { it.id }.toMutableSet()
        val urls = mutableListOf<Pair<String, String>>()
        for (item in state.home.continueWatching + state.movies + state.shows) {
            if (urls.size >= MAX_CANDIDATES) break
            if (!seen.add(item.id)) continue
            val url = ArtworkUrls.backdrop(session.serverUrl, item, session.accessToken, 480, allowPosterFallback = false) ?: item.backdropUrl
            if (url != null) urls += item.id to url
        }
        preparing = true
        try {
            // Let the page that is opening load its own artwork first.
            kotlinx.coroutines.delay(4000)
            for (chunk in urls.chunked(6)) {
                val found = coroutineScope { chunk.map { (id, url) -> async { analyse(context, id, url) } }.awaitAll() }.filterNotNull()
                candidates = candidates + found
                kotlinx.coroutines.delay(400)
                resolvedHex = ""
                revision++
                if ((best(candidates, latestHex)?.second ?: 0.0) >= EXCELLENT_DOMINANCE) return
            }
            analysedEverything = true
            resolvedHex = ""
            revision++
        } finally {
            preparing = false
        }
    }

    /** The one picture every page shares, or null when nothing is close enough to the accent. */
    fun pick(context: Context, accent: Color): Candidate? {
        val hex = AccentPreferences.hexFrom(accent)
        latestHex = hex
        if (resolvedHex == hex) return resolved
        resolvedHex = hex
        resolved = saved(context, hex) ?: best(candidates, hex)?.first?.also { remember(context, hex, it) }
        return resolved
    }

    private fun savedKey(hex: String) = "page-backdrop-pick.v2.$userKey.$hex"

    private fun saved(context: Context, hex: String): Candidate? {
        val raw = prefs(context).getString(savedKey(hex), null) ?: return null
        val parts = raw.split("|", limit = 2)
        return if (parts.size == 2) Candidate(parts[0], parts[1], DoubleArray(0), 0.0) else null
    }

    private fun remember(context: Context, hex: String, candidate: Candidate) {
        prefs(context).edit().putString(savedKey(hex), "${candidate.id}|${candidate.url}").apply()
    }

    private fun best(items: List<Candidate>, hex: String): Pair<Candidate, Double>? {
        val hsv = FloatArray(3).also { android.graphics.Color.colorToHSV(android.graphics.Color.parseColor(hex), it) }
        val hue = hsv[0] / 360.0
        return items.map { it to score(it, hue, hsv[1]) }.filter { it.second >= REQUIRED_DOMINANCE }.maxByOrNull { it.second }
    }

    /** 0..1: how much of the picture's colour is the accent's hue. A grey accent wants a nearly colourless picture. */
    private fun score(c: Candidate, hue: Double, saturation: Float): Double {
        if (saturation < 0.15f) return if (c.weight < 0.04) 1.0 else 0.0
        if (c.weight < 0.04) return 0.0
        var matched = 0.0
        var clashing = 0.0
        for (i in 0 until BINS) {
            val centre = (i + 0.5) / BINS
            val d = Math.abs(centre - hue)
            val distance = minOf(d, 1 - d)
            matched += c.histogram[i] * maxOf(0.0, 1 - distance / HUE_WINDOW)
            if (distance > CLASH_DISTANCE) clashing += c.histogram[i]
        }
        // A clashing second colour (a red sky over a blue accent) disqualifies a picture however much blue it has.
        if (clashing / c.weight > MAX_CLASH) return 0.0
        return matched / c.weight
    }

    private suspend fun analyse(context: Context, id: String, url: String): Candidate? = withContext(Dispatchers.Default) {
        val request = ImageRequest.Builder(context).data(url).size(32, 18).allowHardware(false)
            // Hundreds of backdrops must not push the open page's posters out of the caches.
            .memoryCachePolicy(CachePolicy.DISABLED).diskCachePolicy(CachePolicy.DISABLED).build()
        val result = runCatching { context.imageLoader.execute(request) }.getOrNull() as? SuccessResult ?: return@withContext null
        val bitmap = runCatching { result.drawable.toBitmap(32, 18) }.getOrNull() ?: return@withContext null
        val histogram = DoubleArray(BINS)
        var total = 0.0
        val hsv = FloatArray(3)
        for (x in 0 until bitmap.width) for (y in 0 until bitmap.height) {
            android.graphics.Color.colorToHSV(bitmap.getPixel(x, y), hsv)
            if (hsv[2] <= 0.12f || hsv[1] <= 0.001f) continue
            val weight = (hsv[1] * hsv[2]).toDouble()
            histogram[minOf(BINS - 1, (hsv[0] / 360f * BINS).toInt())] += weight
            total += weight
        }
        val pixels = (bitmap.width * bitmap.height).toDouble()
        Candidate(id, url, DoubleArray(BINS) { histogram[it] / pixels }, total / pixels)
    }
}

/** The shared picture behind a page, heavily frosted and dimmed so text stays readable. Nothing when the setting is off. */
@Composable
fun PageBackdropLayer(page: String) {
    if (!PageBackdropPreferences.enabled) return
    val context = LocalContext.current
    PageBackdropStore.revision
    val pick = PageBackdropStore.pick(context, AccentPreferences.color) ?: return
    Box(Modifier.fillMaxSize()) {
        AsyncImage(
            model = pick.url,
            contentDescription = null,
            contentScale = ContentScale.Crop,
            // Blur needs Android 12; older phones get the dimmed, unblurred picture.
            modifier = Modifier.fillMaxSize().alpha(0.5f).blur(46.dp),
        )
        // The frosting: a milky veil over the blurred picture, then a fade to black.
        Box(Modifier.fillMaxSize().background(Color.White.copy(alpha = 0.05f)))
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(listOf(ZelefinBlack.copy(alpha = 0.3f), ZelefinBlack.copy(alpha = 0.88f))),
            ),
        )
    }
}

/** The usual black page, unless pictures are on and [PageBackdropLayer] supplies the background. */
fun Modifier.pageSurface(): Modifier = if (PageBackdropPreferences.enabled) this else background(ZelefinBlack)

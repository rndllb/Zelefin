package app.zelefin.client.ui

import android.os.Build
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.unit.dp
import app.zelefin.core.MediaItem
import app.zelefin.core.MediaKind

/** Hides the picture and description of episodes not started yet, so they can't give the story away. */
internal fun hidesSpoilers(item: MediaItem): Boolean =
    PosterBadgePreferences.hidesSpoilers && item.kind == MediaKind.Episode && !item.isWatched && item.playbackPosition <= 0

internal fun spoilerSafeOverview(item: MediaItem): String? =
    if (hidesSpoilers(item) && !item.overview.isNullOrBlank()) "Hidden until you watch it." else item.overview

/** Blur needs Android 12; older versions fade the still almost out instead. */
internal fun Modifier.spoilerBlur(item: MediaItem): Modifier = when {
    !hidesSpoilers(item) -> this
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> blur(24.dp)
    else -> alpha(0.06f)
}

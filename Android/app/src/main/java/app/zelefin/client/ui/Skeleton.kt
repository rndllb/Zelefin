package app.zelefin.client.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The pulsing grey fill behind artwork and text that are still loading. */
fun Modifier.skeleton(active: Boolean = true): Modifier = if (!active) this else composed {
    val pulse by rememberInfiniteTransition(label = "skeleton").animateFloat(
        initialValue = 0.14f,
        targetValue = 0.05f,
        animationSpec = infiniteRepeatable(tween(850, easing = LinearEasing), RepeatMode.Reverse),
        label = "skeleton",
    )
    drawBehind { drawRect(Color.White.copy(alpha = pulse)) }
}

@Composable
fun SkeletonBlock(modifier: Modifier, corner: Dp = 8.dp) {
    Box(modifier.clip(RoundedCornerShape(corner)).skeleton())
}

/** Lines of text that haven't arrived, the last one short like the end of a paragraph. */
@Composable
fun SkeletonLines(count: Int = 3, modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        repeat(count) { index ->
            SkeletonBlock(Modifier.fillMaxWidth(if (index == count - 1 && count > 1) 0.6f else 1f).height(13.dp), 5.dp)
        }
    }
}

@Composable
private fun SkeletonCard(modifier: Modifier, ratio: Float) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(7.dp)) {
        SkeletonBlock(Modifier.fillMaxWidth().aspectRatio(ratio), 10.dp)
        SkeletonBlock(Modifier.fillMaxWidth(0.8f).height(12.dp), 4.dp)
        SkeletonBlock(Modifier.fillMaxWidth(0.45f).height(10.dp), 4.dp)
    }
}

/** A list of rows, such as users or scheduled tasks, before it arrives. */
@Composable
fun SkeletonList(rows: Int = 6) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        repeat(rows) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                SkeletonBlock(Modifier.size(44.dp), 10.dp)
                SkeletonLines(2, Modifier.weight(1f))
            }
        }
    }
}

/** A grid of titles before it arrives. */
@Composable
fun SkeletonGrid(modifier: Modifier = Modifier, rows: Int = 4) {
    BoxWithConstraints(modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
        val columns = (maxWidth / 120.dp).toInt().coerceAtLeast(3)
        Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
            repeat(rows) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    repeat(columns) { SkeletonCard(Modifier.weight(1f), 2f / 3f) }
                }
            }
        }
    }
}

@Composable
private fun SkeletonRow(cardWidth: Dp, ratio: Float) {
    Column(Modifier.padding(start = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SkeletonBlock(Modifier.size(width = 150.dp, height = 18.dp), 6.dp)
        // Runs off the trailing edge, like a real row.
        Row(
            Modifier.fillMaxWidth().wrapContentWidth(Alignment.Start, unbounded = true),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            repeat(8) { SkeletonCard(Modifier.width(cardWidth), ratio) }
        }
    }
}

/** Home before the first rows arrive. */
@Composable
fun SkeletonHome() {
    Column(verticalArrangement = Arrangement.spacedBy(28.dp)) {
        SkeletonBlock(Modifier.fillMaxWidth().height(360.dp), 0.dp)
        SkeletonRow(220.dp, 16f / 9f)
        SkeletonRow(118.dp, 2f / 3f)
    }
}

/** A title's page before anything about it is known. */
@Composable
fun SkeletonDetail(modifier: Modifier = Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(22.dp)) {
        SkeletonBlock(Modifier.fillMaxWidth().height(360.dp), 0.dp)
        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            SkeletonBlock(Modifier.size(width = 220.dp, height = 26.dp))
            SkeletonBlock(Modifier.size(width = 160.dp, height = 13.dp), 5.dp)
            SkeletonLines()
        }
        // Wide cards, the shape of a show's episodes, then a row of posters.
        SkeletonRow(220.dp, 16f / 9f)
        SkeletonRow(118.dp, 2f / 3f)
    }
}

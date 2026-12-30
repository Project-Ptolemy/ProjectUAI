package dev.projectuai.relay.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.semantics.clearAndSetSemantics

/** The eleven rays of the Project UAI mark, clockwise. The same shapes as ic_brand.xml. */
private val RAYS = listOf(
    "M10.31,11.40 L22.07,9.75 L22.36,11.79 L10.60,13.45 Z", "M11.07,10.55 L20.28,14.65 L19.25,16.95 L10.04,12.85 Z",
    "M11.87,10.61 L17.98,20.38 L16.35,21.40 L10.25,11.63 Z", "M12.93,10.94 L12.75,21.62 L10.44,21.58 L10.63,10.90 Z",
    "M13.29,11.72 L6.24,21.43 L4.73,20.33 L11.78,10.62 Z", "M13.46,12.92 L3.78,16.84 L2.83,14.48 L12.51,10.57 Z",
    "M12.83,13.55 L1.33,11.10 L1.77,9.04 L13.27,11.48 Z", "M11.80,14.06 L4.59,6.85 L6.37,5.07 L13.58,12.28 Z",
    "M11.13,13.74 L8.43,2.05 L10.28,1.62 L12.98,13.31 Z", "M10.21,13.06 L14.04,3.09 L16.19,3.91 L12.36,13.89 Z",
    "M10.11,12.19 L19.65,5.51 L20.78,7.13 L11.24,13.80 Z",
)

/**
 * The mark shows the state at a glance: grey when off, breathing while it waits for
 * Roblox, solid when connected, and running light around its rays during a reply.
 */
@Composable
internal fun RelayEmblem(mood: Mood, modifier: Modifier = Modifier) {
    val colors = LocalRelayColors.current
    val paths = remember { RAYS.map { PathParser().parsePathString(it).toPath() } }
    val target = when (mood) {
        Mood.OFF, Mood.PAUSED -> colors.quiet
        Mood.FAILED -> MaterialTheme.colorScheme.error
        else -> colors.brand
    }
    val ink by animateColorAsState(target, tween(420), label = "ink")
    val disc by animateColorAsState(if (mood == Mood.OFF || mood == Mood.PAUSED) colors.sunk else colors.brandSoft, tween(420), label = "disc")
    val edge by animateColorAsState(if (mood == Mood.OFF || mood == Mood.PAUSED) MaterialTheme.colorScheme.outlineVariant else colors.brandLine,
        tween(420), label = "edge")
    // Only a moving state runs a clock, so an idle screen draws nothing new.
    val phase = when (mood) {
        Mood.WORKING -> rememberInfiniteTransition(label = "working").animateFloat(0f, RAYS.size.toFloat(),
            infiniteRepeatable(tween(1500, easing = LinearEasing)), label = "ray").value
        Mood.WAITING -> rememberInfiniteTransition(label = "waiting").animateFloat(0.4f, 1f,
            infiniteRepeatable(tween(1600, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "breath").value
        else -> 1f
    }
    Canvas(modifier.clearAndSetSemantics {}) {
        val radius = size.minDimension / 2
        drawCircle(disc, radius)
        drawCircle(edge, radius - 1f, style = Stroke(2f))
        val unit = size.minDimension * 0.56f / 24f
        withTransform({
            translate(center.x - 12f * unit, center.y - 12f * unit)
            scale(unit, unit, Offset.Zero)
        }) {
            paths.forEachIndexed { index, path ->
                val strength = when (mood) {
                    Mood.WORKING -> {
                        val behind = ((phase - index) % RAYS.size + RAYS.size) % RAYS.size
                        1f - 0.8f * (behind / RAYS.size)
                    }
                    Mood.WAITING -> phase
                    Mood.OFF, Mood.PAUSED -> 0.55f
                    else -> 1f
                }
                // Rays overlap in the middle, so they mix with the disc instead of turning transparent.
                drawPath(path, lerp(disc, ink, strength))
            }
        }
    }
}

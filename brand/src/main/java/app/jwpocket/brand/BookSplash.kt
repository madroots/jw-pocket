package app.jwpocket.brand

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.sin

/*
 * Timeline (ms). It starts exactly as the system splash left the icon; the
 * play button presses in and pops, the pages lift a little, then a circle
 * opens from the play button onto the app underneath while the mark grows
 * and fades.
 */
private const val TOTAL = 1050f
private const val PRESS_START = 120f
private const val PRESS_END = 220f
private const val POP_END = 340f
private const val SETTLE_END = 430f
private const val LIFT_START = 200f
private const val LIFT_END = 520f
private const val OPEN_START = 460f
private const val FADE_END = 820f

/*
 * The mark in icon units: the paths of res/drawable/ic_launcher_foreground.xml
 * (the 108-unit adaptive-icon viewport). Keep the two in step, because the first
 * frame has to match the system splash exactly.
 */
private const val LEFT_PAGE = "M53.156 59.695 C46.828 55.055 37.125 53.789 29.32 55.688 L29.32 76.359 C37.125 74.461 46.828 75.516 53.156 80.367 Z"
private const val RIGHT_PAGE = "M54.844 59.695 C61.172 55.055 70.875 53.789 78.68 55.688 L78.68 76.359 C70.875 74.461 61.172 75.516 54.844 80.367 Z"
private const val TRIANGLE = "M51.458 35.1 L59.509 39.572 C60.308 40.017 60.308 40.561 59.509 41.006 L51.458 45.478 C50.658 45.923 50.167 45.634 50.167 44.719 L50.167 35.859 C50.167 34.944 50.658 34.655 51.458 35.1 Z"
private val PLAY_CENTER = Offset(54f, 40.289f)
private const val PLAY_RADIUS = 12.445f
private const val ICON_CENTER = 54f

private val Navy = Color(0xFF1F2B4D) // @color/brand_splash_background
private val Brass = Color(0xFFF2B850)
private val Page = Color(0xFFFFF8EA)
private val PageShade = Color(0xFFF1E6D2)

@Composable
internal fun BookSplash(icon: Rect?, onFirstFrame: () -> Unit, onFinished: () -> Unit) {
    val clock = remember { Animatable(0f) }
    val mark = remember { Mark() }
    LaunchedEffect(Unit) {
        // By the second frame callback the first overlay frame is on screen.
        withFrameNanos { }
        withFrameNanos { }
        onFirstFrame()
    }
    LaunchedEffect(Unit) {
        clock.animateTo(TOTAL, tween(TOTAL.toInt(), easing = LinearEasing))
        onFinished()
    }
    Canvas(
        Modifier
            .fillMaxSize()
            // Offscreen so the opening circle can punch through to the app.
            .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
            // Swallows touches meant for the app underneath; a tap skips the rest.
            .pointerInput(Unit) { detectTapGestures { onFinished() } },
    ) {
        with(mark) { draw(clock.value, icon) }
    }
}

private class Mark {
    private val leftPage = PathParser().parsePathString(LEFT_PAGE).toPath()
    private val rightPage = PathParser().parsePathString(RIGHT_PAGE).toPath()
    private val triangle = PathParser().parsePathString(TRIANGLE).toPath()

    fun DrawScope.draw(t: Float, icon: Rect?) {
        drawRect(Navy)

        // Where the system drew the icon (TV shows no system splash: the middle, at its size).
        val center = icon?.center ?: Offset(size.width / 2f, size.height / 2f)
        val unit = (icon?.width ?: 288.dp.toPx()) / 108f
        val open = ease(phase(t, OPEN_START, TOTAL))
        val grow = 1f + 0.6f * ease(phase(t, OPEN_START, FADE_END))
        val alpha = 1f - phase(t, OPEN_START + 80f, FADE_END)
        val s = unit * grow
        val origin = center - Offset(ICON_CENTER * s, ICON_CENTER * s)

        // The play button: pressed in, popped out past its size, settled.
        val press = when {
            t < PRESS_START -> 1f
            t < PRESS_END -> lerp(1f, 0.86f, ease(phase(t, PRESS_START, PRESS_END)))
            t < POP_END -> lerp(0.86f, 1.16f, ease(phase(t, PRESS_END, POP_END)))
            else -> lerp(1.16f, 1f, ease(phase(t, POP_END, SETTLE_END)))
        }
        // The pages lift and come back down.
        val lift = -2.2f * bell(phase(t, LIFT_START, LIFT_END))

        if (alpha > 0f) withTransform({ translate(origin.x, origin.y); scale(s, s, Offset.Zero) }) {
            translate(top = lift) {
                drawPath(leftPage, Page, alpha = alpha)
                drawPath(rightPage, PageShade, alpha = alpha)
            }
            scale(press, press, PLAY_CENTER) {
                drawCircle(Brass, PLAY_RADIUS, PLAY_CENTER, alpha = alpha)
                drawPath(triangle, Navy, alpha = alpha)
            }
        }

        // The circle that opens onto the app, from the play button.
        if (open > 0f) {
            val from = origin + PLAY_CENTER * s
            val reach = hypot(maxOf(from.x, size.width - from.x), maxOf(from.y, size.height - from.y))
            drawCircle(Color.Black, reach * open, from, blendMode = BlendMode.DstOut)
        }
    }
}

private fun phase(t: Float, start: Float, end: Float) = ((t - start) / (end - start)).coerceIn(0f, 1f)
private fun ease(x: Float) = FastOutSlowInEasing.transform(x)
private fun bell(x: Float) = sin(x * PI.toFloat())
private fun lerp(a: Float, b: Float, f: Float) = a + (b - a) * f

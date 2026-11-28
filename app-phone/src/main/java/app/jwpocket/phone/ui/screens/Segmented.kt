package app.jwpocket.phone.ui.screens

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import app.jwpocket.phone.ui.theme.Pocket
import kotlin.math.roundToInt

/**
 * Two or more choices on a quiet track: a grey pill with a soft stitched seam
 * (like a suit pocket) springs under the chosen one, which gets a small red
 * dot. Red stays for play buttons and the tab bar. Long names wrap.
 */
@Composable
fun Segmented(options: List<String>, selected: Int, onSelect: (Int) -> Unit, modifier: Modifier = Modifier) {
    var trackWidth by remember { mutableIntStateOf(0) }
    // The same springy feel as the tab bar: a little overshoot, then it settles.
    val position by animateFloatAsState(
        selected.toFloat(),
        spring(dampingRatio = 0.62f, stiffness = Spring.StiffnessMediumLow),
        label = "thumb",
    )
    Box(
        modifier
            .fillMaxWidth()
            .clip(TRACK)
            .background(Pocket.Surface)
            .padding(4.dp)
            .height(IntrinsicSize.Min)
            .onSizeChanged { trackWidth = it.width }
            .selectableGroup()
    ) {
        Box(
            Modifier
                .fillMaxHeight()
                .fillMaxWidth(1f / options.size)
                .offset { IntOffset((position * trackWidth / options.size).roundToInt(), 0) }
                .clip(THUMB)
                .background(Pocket.SurfaceHighest)
                .drawBehind { stitch() }
        )
        Row(Modifier.fillMaxWidth()) {
            options.forEachIndexed { i, label ->
                val chosen = i == selected
                val color by animateColorAsState(if (chosen) Pocket.TextPrimary else Pocket.TextSecondary, tween(220), label = "label")
                val dot by animateFloatAsState(if (chosen) 1f else 0f, spring(dampingRatio = 0.5f, stiffness = Spring.StiffnessMedium), label = "dot")
                Row(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .clip(THUMB)
                        .selectable(selected = chosen, role = Role.Tab, onClick = { onSelect(i) })
                        .padding(horizontal = 10.dp, vertical = 10.dp),
                    horizontalArrangement = androidx.compose.foundation.layout.Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (dot > 0.01f) {
                        Box(Modifier.size(6.dp).graphicsLayer { scaleX = dot; scaleY = dot }.background(Pocket.Accent, CircleShape))
                        Spacer(Modifier.width(7.dp * dot))
                    }
                    Text(
                        label, style = MaterialTheme.typography.labelLarge, color = color,
                        maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
                    )
                }
            }
        }
    }
}

private val TRACK = RoundedCornerShape(14.dp)
private val THUMB = RoundedCornerShape(10.dp)

/** A soft dashed seam just inside the pill's edge. */
private fun androidx.compose.ui.graphics.drawscope.DrawScope.stitch() {
    val inset = 4.dp.toPx()
    val stroke = 1.dp.toPx()
    drawRoundRect(
        color = Pocket.Accent.copy(alpha = 0.38f),
        topLeft = Offset(inset, inset),
        size = Size(size.width - inset * 2, size.height - inset * 2),
        cornerRadius = CornerRadius(7.dp.toPx()),
        style = Stroke(width = stroke, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))),
    )
}

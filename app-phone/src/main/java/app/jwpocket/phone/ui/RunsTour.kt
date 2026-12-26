package app.jwpocket.phone.ui

import android.os.Build
import android.view.WindowManager
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.theme.Pocket
import kotlinx.coroutines.delay
import kotlin.math.min
import kotlin.math.roundToInt

/** The steps of the reading cycles tour. */
enum class TourStep {
    /** The ⋮ button of the Bible tab is lit: tap it. */
    Menu,
    /** The menu is open, its Reading cycles entry is lit: tap it. */
    Entry,
    /** The Reading cycles sheet is open: a last word, then the tour ends. */
    Sheet,
}

/**
 * The guided tour that "Show me" on the reading cycles What's new card starts: [step] (null = no tour), and
 * where its targets are, set by the ⋮ button and the menu entry themselves.
 * It runs once: the card that starts it is marked seen when it's tapped, finished or skipped alike.
 */
@Stable
class RunsTour {
    var step: TourStep? by mutableStateOf(null)
    /** The Bible tab's ⋮ button. */
    var menuButton: LayoutCoordinates? by mutableStateOf(null)
    /** The Reading cycles entry in the ⋮ menu (while the menu is open). */
    var menuEntry: LayoutCoordinates? by mutableStateOf(null)
}

/**
 * The tour on top of everything, in its own window, above the ⋮ menu (a popup) and the sheet (a dialog):
 * the screen dimmed except for the target, a hint next to it, Skip at the bottom. Only the target answers taps;
 * Back is Skip.
 */
@Composable
internal fun RunsTourOverlay() {
    val pocket = LocalPocket.current
    val tour = pocket.tour
    val step = tour.step ?: return
    val end = { tour.step = null }
    when (step) {
        TourStep.Menu, TourStep.Entry -> Spotlight(
            target = if (step == TourStep.Menu) tour.menuButton else tour.menuEntry,
            round = step == TourStep.Menu,
            // The menu opens with an animation: light the entry where it ends up.
            settleMillis = if (step == TourStep.Entry) 320L else 0L,
            hint = stringResource(if (step == TourStep.Menu) R.string.tour_runs_menu else R.string.tour_runs_entry),
            onTarget = {
                if (step == TourStep.Menu) {
                    tour.step = TourStep.Entry
                } else {
                    tour.step = TourStep.Sheet
                    pocket.runView.runsRequested = true
                }
            },
            onSkip = end,
        )
        TourStep.Sheet -> SheetHint(onDone = end)
    }
}

/**
 * A full-screen window without the platform's dim (the tour draws its own), drawn under the system bars.
 * The window itself is made as big as the screen. usePlatformDefaultWidth stays on for that: off, Compose
 * caps the content at the screen without its system bars (Android 14 and older), which leaves bright bands.
 */
@Composable
private fun TourWindow(onBack: () -> Unit, content: @Composable () -> Unit) {
    Dialog(
        onDismissRequest = onBack,
        properties = DialogProperties(dismissOnClickOutside = false, usePlatformDefaultWidth = true, decorFitsSystemWindows = false),
    ) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect {
            window?.apply {
                setDimAmount(0f)
                setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT)
                // The status bar and the navigation bar too, and round a camera cutout.
                addFlags(WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    attributes = attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
                }
            }
        }
        content()
    }
}

@Composable
private fun Spotlight(target: LayoutCoordinates?, round: Boolean, settleMillis: Long, hint: String, onTarget: () -> Unit, onSkip: () -> Unit) {
    TourWindow(onBack = onSkip) {
        var self by remember { mutableStateOf<LayoutCoordinates?>(null) }
        var hole by remember { mutableStateOf<Rect?>(null) }
        // Where the target is, in this window; checked again while the step lasts (the screen may still move: a rotation, the menu opening).
        LaunchedEffect(target, self) {
            hole = null
            delay(settleMillis)
            while (true) {
                val me = self
                hole = if (target != null && target.isAttached && me != null && me.isAttached) {
                    val size = target.size
                    Rect(
                        me.screenToLocal(target.localToScreen(Offset.Zero)),
                        me.screenToLocal(target.localToScreen(Offset(size.width.toFloat(), size.height.toFloat()))),
                    )
                } else null
                delay(250)
            }
        }
        val fade by animateFloatAsState(if (self != null) 1f else 0f, tween(220), label = "scrim")
        val pulse by rememberInfiniteTransition(label = "pulse").animateFloat(
            0f, 1f, infiniteRepeatable(tween(1100, easing = FastOutSlowInEasing), RepeatMode.Restart), label = "ring",
        )
        val accent = Pocket.Accent
        val density = LocalDensity.current
        val pad = with(density) { (if (round) 4.dp else 6.dp).toPx() }
        val lit = hole?.inflate(pad)
        Box(
            Modifier.fillMaxSize().onGloballyPositioned { self = it }
                // Everything but the target and Skip swallows taps.
                .pointerInput(Unit) { detectTapGestures { } },
        ) {
            Canvas(Modifier.fillMaxSize().graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)) {
                drawRect(Color.Black.copy(alpha = 0.7f * fade))
                if (lit != null) {
                    val corner = if (round) min(lit.width, lit.height) / 2 else 14.dp.toPx()
                    drawRoundRect(Color.Black, lit.topLeft, lit.size, CornerRadius(corner), blendMode = BlendMode.Clear)
                    drawRoundRect(accent, lit.topLeft, lit.size, CornerRadius(corner), style = Stroke(2.5.dp.toPx()))
                    // A ring that grows out of the target and fades: "here".
                    val grow = 10.dp.toPx() * pulse
                    val ring = lit.inflate(grow)
                    drawRoundRect(
                        accent.copy(alpha = 0.6f * (1 - pulse)), ring.topLeft, ring.size, CornerRadius(corner + grow), style = Stroke(2.dp.toPx()),
                    )
                }
            }
            if (lit != null) {
                // The target itself: tap (or a screen reader's double tap) goes on with the tour.
                with(density) {
                    Box(
                        Modifier.offset { IntOffset(lit.left.roundToInt(), lit.top.roundToInt()) }.size(lit.width.toDp(), lit.height.toDp())
                            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onTarget)
                            .semantics { contentDescription = hint },
                    )
                }
                HintNear(lit, hint)
            }
            // Above the tab bar, a pill that reads on the dimmed screen.
            TextButton(
                onClick = onSkip,
                modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 96.dp),
                colors = ButtonDefaults.textButtonColors(containerColor = Pocket.SurfaceHigh, contentColor = Pocket.TextPrimary),
            ) {
                Text(stringResource(R.string.tour_skip), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(horizontal = 12.dp))
            }
        }
    }
}

/** The hint: under the target when it's in the top half of the screen, else above it; kept on screen. */
@Composable
private fun HintNear(target: Rect, text: String) {
    Layout(content = { Bubble(text) }, modifier = Modifier.fillMaxSize()) { measurables, constraints ->
        val margin = 16.dp.roundToPx()
        val gap = 14.dp.roundToPx()
        val bubble = measurables.first().measure(Constraints(maxWidth = min(constraints.maxWidth - 2 * margin, 320.dp.roundToPx())))
        layout(constraints.maxWidth, constraints.maxHeight) {
            val x = (target.center.x - bubble.width / 2f).roundToInt().coerceIn(margin, (constraints.maxWidth - margin - bubble.width).coerceAtLeast(margin))
            val y = if (target.center.y < constraints.maxHeight / 2f) target.bottom.roundToInt() + gap else target.top.roundToInt() - gap - bubble.height
            bubble.place(x, y)
        }
    }
}

@Composable
private fun Bubble(text: String, action: (@Composable () -> Unit)? = null) {
    Column(
        Modifier.clip(RoundedCornerShape(18.dp)).background(Pocket.Accent).padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = if (action != null) 4.dp else 12.dp)
            .semantics { liveRegion = LiveRegionMode.Polite },
    ) {
        Text(text, color = Pocket.OnAccent, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
        if (action != null) Box(Modifier.align(Alignment.End)) { action() }
    }
}

/** The last step, over the open sheet: what it's for, and Got it. A tap anywhere ends the tour too. */
@Composable
private fun SheetHint(onDone: () -> Unit) {
    // After the sheet's window, so the hint comes on top of it.
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        delay(450)
        shown = true
    }
    if (!shown) return
    TourWindow(onBack = onDone) {
        Box(Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { onDone() } }.statusBarsPadding().padding(16.dp), contentAlignment = Alignment.TopCenter) {
            Box(Modifier.widthIn(max = 360.dp)) {
                Bubble(stringResource(R.string.tour_runs_sheet)) {
                    TextButton(onClick = onDone) {
                        Text(stringResource(R.string.tour_done), color = Pocket.OnAccent, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}

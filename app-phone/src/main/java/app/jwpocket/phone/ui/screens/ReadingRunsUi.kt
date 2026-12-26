package app.jwpocket.phone.ui.screens

import android.os.Build
import android.text.format.DateFormat
import android.view.RoundedCorner
import android.view.View
import android.view.WindowInsets
import androidx.annotation.RequiresApi
import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.os.ConfigurationCompat
import app.jwpocket.core.data.ReadingRun
import app.jwpocket.core.data.RunColors
import app.jwpocket.core.data.RunNames
import app.jwpocket.core.data.RunsState
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.LocalPocket
import app.jwpocket.phone.ui.TourStep
import app.jwpocket.phone.ui.LocalSnackbar
import app.jwpocket.phone.ui.RunView
import app.jwpocket.phone.ui.theme.Pocket
import kotlinx.coroutines.flow.first
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

private val TOTAL = RunsState.TOTAL_CHAPTERS

/** " / 1189" that never breaks from the count before it. */
private val OF_TOTAL = "\u00A0/\u00A0$TOTAL"

/** Calendar days from [startMs] to [endMs], both days counted (a run started and finished on one day: 1). */
private fun calendarDays(startMs: Long, endMs: Long, zone: TimeZone): Int {
    fun epochDay(ms: Long) = Math.floorDiv(ms + zone.getOffset(ms), 24L * 60 * 60_000)
    return (epochDay(endMs) - epochDay(startMs)).toInt().coerceAtLeast(0) + 1
}

/** A run's colour (one of JW Library's highlight colours). */
internal fun runColor(index: Int): Color = Color(RunColors.argb[RunColors.valid(index)])

/** A run colour for small marks (ticks, rings): darker on light themes, a touch lighter on dark ones, so it reads on the tile. */
internal fun runInk(color: Color): Color = if (Pocket.palette.light) lerp(color, Color.Black, 0.4f) else lerp(color, Color.White, 0.15f)

/** A heard chapter's tile. */
internal fun runFill(color: Color): Color = color.copy(alpha = if (Pocket.palette.light) 0.34f else 0.24f)

/** A year mixes runs: grey instead of a run's colour. */
private val yearColor: Color get() = if (Pocket.palette.light) Color(0xFF8B909A) else Color(0xFFC3C8D2)

@StringRes
private fun colourName(index: Int): Int = when (RunColors.valid(index)) {
    0 -> R.string.runs_colour_yellow
    1 -> R.string.runs_colour_green
    2 -> R.string.runs_colour_blue
    3 -> R.string.runs_colour_pink
    4 -> R.string.runs_colour_orange
    else -> R.string.runs_colour_purple
}

private val YEAR_NAME = Regex("^\\d{4}")

/** A run inside a sentence: "run 2026" for runs named after a year, otherwise its name ("Run 1"). */
@Composable
internal fun runLabel(run: ReadingRun): String =
    if (YEAR_NAME.containsMatchIn(run.name)) stringResource(R.string.runs_run_year, run.name) else run.name

/** A run on its own (titles, lists): "Run 2026" for runs named after a year, otherwise its name. */
@Composable
internal fun runTitle(run: ReadingRun): String =
    if (YEAR_NAME.containsMatchIn(run.name)) stringResource(R.string.runs_run_year_title, run.name) else run.name

/**
 * What the Bible screens show for the run view: the chapters [heard] (filled in [color]).
 * [run] is the past run looked at, [year] the year looked at; both null = now (the current run).
 * [legend]: the heard swatch's label (null = "heard").
 */
@Immutable
internal class GridLens(
    val view: RunView,
    val heard: Set<Int>,
    val color: Color,
    val run: ReadingRun?,
    val year: Int?,
    val legend: String?,
) {
    val isCurrent: Boolean get() = view == RunView.Current
}

@Composable
internal fun rememberGridLens(runs: RunsState, view: RunView): GridLens {
    val palette = Pocket.palette
    return remember(runs, view, palette) {
        val zone = TimeZone.getDefault()
        when (view) {
            is RunView.Run -> runs.runs.firstOrNull { it.id == view.id }?.let { run ->
                GridLens(view, runs.marks(run.id).keys, runColor(run.color), run, null, run.name)
            }
            is RunView.Year -> GridLens(view, runs.yearHeard(view.year, zone), yearColor, null, view.year, view.year.toString())
            RunView.Current -> null
        } ?: GridLens(RunView.Current, runs.currentHeard, runColor(runs.current?.color ?: RunColors.FIRST), null, null, null)
    }
}

/** The colour of the frame round the screen while looking back; null = now (no frame). */
internal fun pastColor(runs: RunsState, view: RunView): Color? = when (view) {
    is RunView.Run -> runs.runs.firstOrNull { it.id == view.id }?.let { runColor(it.color) }
    is RunView.Year -> yearColor
    RunView.Current -> null
}

@Composable
internal fun locale(): Locale = ConfigurationCompat.getLocales(LocalContext.current.resources.configuration)[0] ?: Locale.getDefault()

@Composable
internal fun rememberDateFormat(skeleton: String): SimpleDateFormat {
    val locale = locale()
    return remember(locale, skeleton) { SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, skeleton), locale) }
}

@Composable
internal fun Dot(color: Color, size: Dp) {
    Box(Modifier.size(size).clip(CircleShape).background(color))
}

/** "5 Jan – 2 Nov 2025" (the year once when both dates are in it). */
@Composable
private fun runDates(run: ReadingRun): String {
    val full = rememberDateFormat("dMMMyyyy")
    val short = rememberDateFormat("dMMM")
    val end = run.endedAt ?: run.startedAt
    val zone = remember { TimeZone.getDefault() }
    val sameYear = RunsState.yearOf(run.startedAt, zone) == RunsState.yearOf(end, zone)
    return "${(if (sameYear) short else full).format(Date(run.startedAt))} – ${full.format(Date(end))}"
}

/**
 * The bar at the top while looking back at a past run or a year: what is shown, and
 * Back to now. It goes with the frame round the whole screen (PastFrame).
 */
@Composable
internal fun PastBanner(runs: RunsState, lens: GridLens, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val (title, detail) = when {
        lens.run != null -> stringResource(R.string.runs_viewing_title, runTitle(lens.run)) to runDates(lens.run)
        lens.year != null -> stringResource(R.string.runs_viewing_title, "${lens.year}") to
            pluralStringResource(R.plurals.runs_year_detail, lens.heard.size, lens.heard.size)
        else -> return
    }
    val color = lens.color
    Row(
        modifier.padding(horizontal = 12.dp, vertical = 6.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp))
            .background(color.copy(alpha = if (Pocket.palette.light) 0.16f else 0.14f))
            .border(1.dp, color.copy(alpha = 0.35f), RoundedCornerShape(16.dp))
            .padding(start = 12.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(30.dp).clip(CircleShape).background(color), contentAlignment = Alignment.Center) {
            Icon(if (lens.run != null) Icons.Rounded.Flag else Icons.Rounded.CalendarMonth, null, tint = ON_RUN_COLOR, modifier = Modifier.size(18.dp))
        }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
            Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(detail, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Spacer(Modifier.width(8.dp))
        // 48 dp to touch, a 40 dp pill to see.
        Box(Modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(50)).clickable(role = Role.Button, onClick = onBack), contentAlignment = Alignment.Center) {
            Row(
                Modifier.heightIn(min = 40.dp).clip(RoundedCornerShape(50)).background(Pocket.TextPrimary).padding(start = 10.dp, end = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.AutoMirrored.Rounded.ArrowForward, null, tint = Pocket.Background, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(5.dp))
                Text(stringResource(R.string.runs_back_to_now), color = Pocket.Background, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, maxLines = 1)
            }
        }
    }
}

/**
 * The run colour round the whole screen while looking back, so nobody forgets they are in the past.
 * It follows the screen's own rounded corners (see [rememberScreenCorners]).
 */
@Composable
internal fun PastFrame(modifier: Modifier = Modifier) {
    val pocket = LocalPocket.current
    val runs by pocket.core.runs.state.collectAsState()
    val color = pastColor(runs, pocket.runView.view) ?: return
    val corners = rememberScreenCorners()
    var origin by remember { mutableStateOf(Offset.Zero) }
    Canvas(modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInWindow() }) {
        val width = FRAME_WIDTH.toPx()
        if (corners == null) {
            // Corners unknown: a rounded frame that fades inwards, so a rounded screen cutting its corners off doesn't show.
            drawSoftFrame(color, SOFT_DEPTH.toPx(), SOFT_RADIUS.toPx())
        } else {
            drawPath(framePath(size, corners, origin, width), color, style = Stroke(width))
        }
    }
}

private val FRAME_WIDTH = 4.dp

/** The soft frame: how far it fades in, and its corners' radius (rounder than most screens, so it still shows along their corners). */
private val SOFT_DEPTH = 10.dp
private val SOFT_RADIUS = 56.dp

/**
 * The display's rounded corners, in window pixels: for each (top left, top right, bottom right, bottom left)
 * the centre of its arc and its radius (0 = square). Null when the system names no rounded corner at all:
 * before Android 12, and on phones that don't report theirs (some do, round as they are), which Android
 * can't tell from a square screen. Read again when the window's insets change (turned, folded, another display).
 */
@Composable
private fun rememberScreenCorners(): List<ScreenCorner>? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
    val view = LocalView.current
    var corners by remember(view) { mutableStateOf(ScreenCorners.of(view.rootWindowInsets)) }
    DisposableEffect(view) {
        val listener = View.OnLayoutChangeListener { v, _, _, _, _, _, _, _, _ -> corners = ScreenCorners.of(v.rootWindowInsets) }
        view.addOnLayoutChangeListener(listener)
        onDispose { view.removeOnLayoutChangeListener(listener) }
    }
    return corners
}

/** The Android 12+ calls on their own, so older phones never load a class that names RoundedCorner. */
@RequiresApi(Build.VERSION_CODES.S)
private object ScreenCorners {
    private val POSITIONS = intArrayOf(
        RoundedCorner.POSITION_TOP_LEFT, RoundedCorner.POSITION_TOP_RIGHT, RoundedCorner.POSITION_BOTTOM_RIGHT, RoundedCorner.POSITION_BOTTOM_LEFT,
    )

    fun of(insets: WindowInsets?): List<ScreenCorner>? {
        val corners = POSITIONS.map { position -> insets?.getRoundedCorner(position) }
        if (corners.all { it == null }) return null
        return corners.map { corner -> corner?.let { ScreenCorner(Offset(it.center.x.toFloat(), it.center.y.toFloat()), it.radius.toFloat()) } ?: ScreenCorner.SQUARE }
    }
}

/** A corner of the display: the centre of its arc (window pixels) and its radius (0 = square). Compared by value: a layout with the same corners redraws nothing. */
@Immutable
private data class ScreenCorner(val center: Offset, val radius: Float) {
    companion object {
        val SQUARE = ScreenCorner(Offset.Zero, 0f)
    }
}

/**
 * The frame's centre line, [width] wide strokes: each rounded corner of the display is an arc round that
 * corner's own centre, half a stroke inside the screen's edge, so the frame's outer edge lies on the edge.
 * A corner whose arc isn't at this window's corner (split screen, a window not touching it) stays square.
 */
private fun framePath(size: Size, corners: List<ScreenCorner>, origin: Offset, width: Float): Path {
    val half = width / 2
    val box = Rect(half, half, size.width - half, size.height - half)
    // Each corner of the window, and which way is inwards from it.
    val ends = listOf(Offset(0f, 0f), Offset(size.width, 0f), Offset(size.width, size.height), Offset(0f, size.height))
    val radii = corners.mapIndexed { i, corner ->
        val center = corner.center - origin
        val expected = ends[i] + Offset(if (i == 0 || i == 3) corner.radius else -corner.radius, if (i < 2) corner.radius else -corner.radius)
        // At this window's corner (a pixel or two either way): the arc's radius less half a stroke.
        if (corner.radius > half && (center - expected).getDistance() < 2f) corner.radius - half else 0f
    }
    return Path().apply {
        addRoundRect(
            RoundRect(
                box,
                topLeft = CornerRadius(radii[0]), topRight = CornerRadius(radii[1]),
                bottomRight = CornerRadius(radii[2]), bottomLeft = CornerRadius(radii[3]),
            )
        )
    }
}

/**
 * The frame as a band of [color] fading inwards over [depth], with rounded corners ([radius] at the
 * outer edge): thin rounded strokes, each a little further in and fainter.
 */
private fun DrawScope.drawSoftFrame(color: Color, depth: Float, radius: Float) {
    val steps = SOFT_STEPS
    val step = depth / steps
    for (i in 0 until steps) {
        val inset = step * (i + 0.5f)
        val fade = 1f - i.toFloat() / steps
        drawRoundRect(
            color.copy(alpha = color.alpha * fade * fade),
            topLeft = Offset(inset, inset), size = Size(size.width - 2 * inset, size.height - 2 * inset),
            cornerRadius = CornerRadius((radius - inset).coerceAtLeast(0f)), style = Stroke(step),
        )
    }
}

private const val SOFT_STEPS = 12

/** A box on the Bible tab: a big [value] (with "/ 1189" when [ofTotal]), a [dot] and a [label] under it. */
@Composable
internal fun StatBox(modifier: Modifier, value: String, ofTotal: Boolean, label: String, dot: Color? = null, tint: Color? = null) {
    Column(
        modifier.clip(RoundedCornerShape(14.dp)).background(Pocket.SurfaceHigh)
            .then(if (tint != null) Modifier.background(tint.copy(alpha = 0.12f)) else Modifier)
            .padding(horizontal = 12.dp, vertical = 10.dp).semantics(mergeDescendants = true) {}
    ) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            if (ofTotal) Text(" / $TOTAL", style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(bottom = 3.dp))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (dot != null) {
                Dot(dot, 8.dp)
                Spacer(Modifier.width(5.dp))
            }
            Text(label, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** The two boxes while looking back: how much of the run (or year) was heard, and over how many days. */
@Composable
internal fun PastStats(runs: RunsState, lens: GridLens, modifier: Modifier = Modifier) {
    val short = rememberDateFormat("dMMM")
    val zone = remember { TimeZone.getDefault() }
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        val run = lens.run
        if (run != null) {
            val count = runs.count(run.id)
            val complete = count >= TOTAL
            // A whole Bible ends with its last chapter heard; a run left unfinished ends when the next one started.
            val end = (if (complete) runs.lastHeardAt(run.id) else null) ?: run.endedAt ?: run.startedAt
            val days = calendarDays(run.startedAt, end, zone)
            StatBox(
                Modifier.weight(1f), "$count", true,
                stringResource(if (complete) R.string.runs_whole_bible_label else R.string.runs_heard_label, run.name),
                dot = lens.color, tint = lens.color,
            )
            StatBox(
                Modifier.weight(1f), "$days", false,
                pluralStringResource(if (complete) R.plurals.runs_days_finished else R.plurals.runs_days_ended, days, short.format(Date(end))),
            )
        } else if (lens.year != null) {
            val days = remember(runs, lens.year) { runs.yearDays(lens.year, zone) }
            StatBox(Modifier.weight(1f), "${lens.heard.size}", true, stringResource(R.string.runs_heard_label, "${lens.year}"), dot = lens.color, tint = lens.color)
            StatBox(Modifier.weight(1f), "$days", false, pluralStringResource(R.plurals.runs_days_listened, days))
        }
    }
}

/** The Bible tab in January, once a year: start a run named after the new year? */
@Composable
internal fun NewYearCard(year: Int, current: ReadingRun, color: Int, onStart: () -> Unit, onDismiss: () -> Unit) {
    val tint = runColor(color)
    Box(Modifier.padding(top = 8.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Pocket.SurfaceHigh)) {
        Column(Modifier.padding(start = 16.dp, end = 14.dp, top = 14.dp, bottom = 10.dp)) {
            Text(stringResource(R.string.runs_new_year).uppercase(), style = MaterialTheme.typography.labelSmall, color = runInk(tint))
            Text(
                stringResource(R.string.runs_new_year_title, "$year"), style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.padding(top = 4.dp, end = 36.dp).semantics { heading() },
            )
            Text(stringResource(R.string.runs_offer_body, current.name), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(top = 2.dp))
            Row(Modifier.padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Pill(stringResource(R.string.runs_start_named, "$year"), onStart)
                Spacer(Modifier.width(8.dp))
                TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.runs_not_now), color = Pocket.TextSecondary) }
            }
        }
        IconButton(onClick = onDismiss, modifier = Modifier.align(Alignment.TopEnd)) {
            Icon(Icons.Rounded.Close, stringResource(R.string.runs_dismiss), tint = Pocket.TextMuted, modifier = Modifier.size(18.dp))
        }
    }
}

/** Every chapter of the current run heard: well done, and a new run is offered (once). */
@Composable
internal fun CompleteCard(run: ReadingRun, finishedAt: Long, onStart: () -> Unit, onDismiss: () -> Unit) {
    val tint = runColor(run.color)
    val format = rememberDateFormat("dMMMyyyy")
    val days = remember(run.startedAt, finishedAt) { calendarDays(run.startedAt, finishedAt, TimeZone.getDefault()) }
    Box(
        Modifier.padding(top = 16.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Pocket.SurfaceHigh)
            .background(Brush.linearGradient(listOf(tint.copy(alpha = 0.28f), tint.copy(alpha = 0.08f), Color.Transparent)))
    ) {
        Confetti(tint, Modifier.align(Alignment.TopEnd).padding(top = 12.dp, end = 14.dp).size(width = 84.dp, height = 60.dp))
        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 18.dp, bottom = 12.dp)) {
            Text(stringResource(R.string.runs_complete_label).uppercase(), style = MaterialTheme.typography.labelSmall, color = runInk(tint))
            Text(
                stringResource(R.string.runs_complete_title, run.name), style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(top = 6.dp, end = 72.dp).semantics { heading() },
            )
            Text(
                pluralStringResource(R.plurals.runs_complete_detail, days, days, TOTAL, format.format(Date(run.startedAt)), format.format(Date(finishedAt))),
                style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(top = 2.dp),
            )
            Row(Modifier.padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Pill(stringResource(R.string.runs_start_new), onStart)
                Spacer(Modifier.width(8.dp))
                TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.runs_not_now), color = Pocket.TextSecondary) }
            }
        }
    }
}

@Composable
private fun Confetti(color: Color, modifier: Modifier) {
    val dots = remember(color) {
        listOf(
            Triple(8f, 30f, color) to 4f, Triple(22f, 10f, runColor(0)) to 3f, Triple(40f, 26f, runColor(4)) to 3.5f, Triple(58f, 8f, color) to 2.5f,
            Triple(70f, 34f, runColor(1)) to 3f, Triple(50f, 48f, runColor(5)) to 2.5f, Triple(30f, 46f, runColor(2)) to 3f, Triple(78f, 14f, runColor(3)) to 2.5f,
        )
    }
    Canvas(modifier) {
        val unit = size.width / 84f
        dots.forEach { (dot, r) -> drawCircle(dot.third, r * unit, Offset(dot.first * unit, dot.second * unit)) }
    }
}

/** A filled button in the app's accent (buttons are the app's; only a run's own marks take its colour). */
@Composable
private fun Pill(label: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Box(
        modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(50)).background(Pocket.Accent)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 18.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, color = Pocket.OnAccent, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** Dark marks on run colours (every run colour is light enough). */
private val ON_RUN_COLOR = Color(0xFF14161B)

/**
 * ⋮ › Runs: Now, the runs before it and the calendar years (a tap looks back at it:
 * the screens show what was heard then), and "Archive this run and start a new one".
 * Each run's pencil renames, recolours or deletes it; looking back changes nothing.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun RunsSheet(runs: RunsState, view: RunView, onView: (RunView) -> Unit, onNewRun: () -> Unit, onDismiss: () -> Unit) {
    val pocket = LocalPocket.current
    val zone = remember { TimeZone.getDefault() }
    val years = remember(runs) { runs.years(zone).reversed().map { it to runs.yearHeard(it, zone).size } }
    val format = rememberDateFormat("dMMMyyyy")
    var editing by rememberSaveable { mutableStateOf<Long?>(null) }
    var deleting by rememberSaveable { mutableStateOf<Long?>(null) }
    val deleteRun = rememberRunDeleter()

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Pocket.Surface) {
        Column(Modifier.verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 20.dp).selectableGroup()) {
            Text(
                stringResource(R.string.runs_title), style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 24.dp).semantics { heading() },
            )
            Text(stringResource(R.string.runs_picker_subtitle), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary, modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 4.dp))

            val current = runs.current
            Spacer(Modifier.height(14.dp))
            PickRow(
                color = runColor(current?.color ?: RunColors.FIRST),
                title = stringResource(R.string.runs_now),
                tag = current?.let { runLabel(it).uppercase(locale()) },
                detail = "${current?.let { runs.count(it.id) } ?: 0}$OF_TOTAL" + (current?.let { " · " + stringResource(R.string.runs_since, format.format(Date(it.startedAt))) } ?: ""),
                trailing = null,
                selected = view == RunView.Current,
                onClick = { onView(RunView.Current) },
                onEdit = current?.let { run -> { editing = run.id } },
                editLabel = current?.let { stringResource(R.string.runs_edit, runTitle(it)) },
            )

            if (runs.past.isNotEmpty()) {
                SectionTitle(stringResource(R.string.runs_earlier))
                runs.past.forEach { run ->
                    val count = runs.count(run.id)
                    PickRow(
                        color = runColor(run.color),
                        title = runTitle(run),
                        tag = null,
                        detail = runDates(run) + " · " + if (count >= TOTAL) stringResource(R.string.runs_whole_bible) else "$count$OF_TOTAL",
                        trailing = stringResource(R.string.common_percent, count * 100 / TOTAL),
                        selected = view == RunView.Run(run.id),
                        onClick = { onView(RunView.Run(run.id)) },
                        onEdit = { editing = run.id },
                        editLabel = stringResource(R.string.runs_edit, runTitle(run)),
                    )
                }
            }

            if (years.isNotEmpty()) {
                SectionTitle(stringResource(R.string.runs_by_year))
                FlowRow(
                    Modifier.padding(horizontal = 22.dp).fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 4,
                ) {
                    years.forEach { (year, count) ->
                        YearChip(year, count, selected = view == RunView.Year(year), Modifier.weight(1f)) { onView(RunView.Year(year)) }
                    }
                    // Short last rows keep the same chip width.
                    repeat((4 - years.size % 4) % 4) { Spacer(Modifier.weight(1f)) }
                }
            }

            Row(
                Modifier.padding(start = 16.dp, end = 16.dp, top = 22.dp).fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(50))
                    .background(Pocket.SurfaceHighest).clickable(role = Role.Button, onClick = onNewRun).padding(13.dp),
                horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Add, null, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                // Before the first chapter there is no run yet, so nothing to archive.
                Text(
                    stringResource(if (current != null) R.string.runs_new_run else R.string.runs_start_new),
                    style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center, modifier = Modifier.weight(1f, fill = false),
                )
            }
        }
    }

    // The run may be gone meanwhile (an Undo of its start, a delete): then there is nothing to edit.
    editing?.let { id -> runs.runs.firstOrNull { it.id == id } }?.let { run ->
        EditRunDialog(
            runs, run,
            onSave = { name, color -> pocket.core.runs.edit(run.id, name, color); editing = null },
            // The only run can't be deleted. The confirm opens over this dialog: Cancel comes back to it as it was.
            onDelete = if (runs.runs.size > 1) ({ deleting = run.id }) else null,
            onDismiss = { editing = null },
        )
    }

    val toDelete = deleting?.let { id -> runs.runs.firstOrNull { it.id == id } }?.takeIf { runs.runs.size > 1 }
    // Gone meanwhile, or now the only run: forget it, so the dialog doesn't come back later.
    LaunchedEffect(runs) { if (deleting != null && runs !== RunsState.EMPTY && toDelete == null) deleting = null }
    toDelete?.let { run ->
        val label = runLabel(run)
        DeleteRunDialog(
            run, label = label,
            // The run current again (ReadingRunsRepository.delete picks it the same way: the newest other run).
            madeCurrent = if (run.isCurrent) runs.runs.lastOrNull { it.id != run.id }?.let { runLabel(it) } else null,
            onDelete = {
                deleting = null
                editing = null
                deleteRun(run, label)
                // The Undo snackbar shows under the sheet: close it.
                onDismiss()
            },
            onDismiss = { deleting = null },
        )
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text.uppercase(locale()), style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted,
        modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 20.dp, bottom = 6.dp).semantics { heading() },
    )
}

/**
 * A row of the Runs sheet: the run's colour (a check when it's the one shown), its name, dates and count,
 * and a pencil ([onEdit], read out as [editLabel]) to rename, recolour or delete it.
 */
@Composable
private fun PickRow(
    color: Color,
    title: String,
    tag: String?,
    detail: String,
    trailing: String?,
    selected: Boolean,
    onClick: () -> Unit,
    onEdit: (() -> Unit)?,
    editLabel: String?,
) {
    Row(
        Modifier.padding(horizontal = 12.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp))
            .then(if (selected) Modifier.background(Pocket.SurfaceHigh) else Modifier),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        PickRowContent(color, title, tag, detail, trailing, selected, onClick, Modifier.weight(1f))
        if (onEdit != null) IconButton(onClick = onEdit, modifier = Modifier.padding(end = 4.dp)) {
            Icon(Icons.Rounded.Edit, editLabel, tint = Pocket.TextSecondary, modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
private fun PickRowContent(color: Color, title: String, tag: String?, detail: String, trailing: String?, selected: Boolean, onClick: () -> Unit, modifier: Modifier) {
    Row(
        modifier.clip(RoundedCornerShape(14.dp))
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .heightIn(min = 56.dp).padding(start = 12.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(28.dp).clip(CircleShape).background(color), contentAlignment = Alignment.Center) {
            if (selected) Icon(Icons.Rounded.Check, null, tint = ON_RUN_COLOR, modifier = Modifier.size(16.dp))
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                if (tag != null) Text(
                    tag, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = Pocket.TextSecondary, maxLines = 1,
                    modifier = Modifier.padding(start = 8.dp).clip(RoundedCornerShape(6.dp)).background(Pocket.SurfaceHighest).padding(horizontal = 7.dp, vertical = 3.dp),
                )
            }
            // Long dates (German, Hungarian) take a second line next to the pencil rather than losing the count.
            Text(detail, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        if (trailing != null) Text(trailing, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = Pocket.TextSecondary, modifier = Modifier.padding(start = 8.dp))
    }
}

@Composable
private fun YearChip(year: Int, count: Int, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val description = pluralStringResource(R.plurals.runs_year_description, count, count, year)
    Column(
        modifier.heightIn(min = 48.dp).widthIn(min = 64.dp).clip(RoundedCornerShape(12.dp))
            .then(if (selected) Modifier.background(Pocket.SurfaceHighest) else Modifier.border(1.dp, Pocket.palette.outline, RoundedCornerShape(12.dp)))
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .semantics(mergeDescendants = true) { contentDescription = description }
            .padding(horizontal = 6.dp, vertical = 7.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("$year", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
        Text(pluralStringResource(R.plurals.runs_year_short, count, count), style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted, maxLines = 1)
    }
}

/**
 * Start a new run? One dialog in the app's own colours: a name (this year by default)
 * and the run's colour (the first one no run uses; colours in use are dimmed).
 */
@Composable
internal fun NewRunDialog(runs: RunsState, onStart: (name: String, color: Int) -> Unit, onDismiss: () -> Unit) {
    // Named after the year it's for: in December that's the coming one.
    val year = remember { GregorianCalendar().let { it.get(Calendar.YEAR) + if (it.get(Calendar.MONTH) == Calendar.DECEMBER) 1 else 0 } }
    var name by rememberSaveable { mutableStateOf(runs.defaultName(year)) }
    var color by rememberSaveable { mutableIntStateOf(runs.nextColor()) }
    val ending = runs.current
    val start = { onStart(name.trim().ifEmpty { runs.defaultName(year) }, color) }
    val strong = SpanStyle(color = Pocket.TextPrimary, fontWeight = FontWeight.Bold)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.runs_new_title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Text(
                    if (ending != null) styledFormat(
                        stringResource(R.string.runs_new_body),
                        "0" to strong, runTitle(ending) to strong, stringResource(R.string.runs_title) to strong,
                    ) else styledFormat(stringResource(R.string.runs_new_body_first), "0" to strong),
                    style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary,
                )
                RunNameField(name, onChange = { name = it }, onDone = start, Modifier.padding(top = 16.dp))
                Text(stringResource(R.string.runs_colour_this), style = MaterialTheme.typography.labelLarge, color = Pocket.TextSecondary, modifier = Modifier.padding(top = 16.dp, bottom = 6.dp))
                Swatches(color, runs.runs.associate { it.color to it.name }) { color = it }
            }
        },
        confirmButton = {
            Button(onClick = start, colors = ButtonDefaults.buttonColors(containerColor = Pocket.Accent, contentColor = Pocket.OnAccent)) {
                Text(stringResource(R.string.runs_start_run))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel), color = Pocket.TextSecondary) } },
        containerColor = Pocket.SurfaceHigh,
    )
}

/**
 * The pencil on a run in the Runs sheet: its name and colour, in the app's own colours like the New run dialog,
 * and Delete run ([onDelete]; null for the only run).
 */
@Composable
private fun EditRunDialog(runs: RunsState, run: ReadingRun, onSave: (name: String, color: Int) -> Unit, onDelete: (() -> Unit)?, onDismiss: () -> Unit) {
    var name by rememberSaveable(run.id) { mutableStateOf(run.name) }
    var color by rememberSaveable(run.id) { mutableIntStateOf(run.color) }
    // An empty name keeps the old one.
    val save = { onSave(name.trim().ifEmpty { run.name }, color) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.runs_edit_title)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                RunNameField(name, onChange = { name = it }, onDone = save)
                Text(stringResource(R.string.runs_colour_this), style = MaterialTheme.typography.labelLarge, color = Pocket.TextSecondary, modifier = Modifier.padding(top = 16.dp, bottom = 6.dp))
                Swatches(color, runs.runs.filter { it.id != run.id }.associate { it.color to it.name }) { color = it }
                if (onDelete != null) {
                    TextButton(
                        onClick = onDelete, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                        modifier = Modifier.padding(top = 12.dp).offset(x = (-12).dp),
                    ) {
                        Icon(Icons.Rounded.Delete, null, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.runs_delete))
                    }
                }
            }
        },
        confirmButton = {
            Button(onClick = save, colors = ButtonDefaults.buttonColors(containerColor = Pocket.Accent, contentColor = Pocket.OnAccent)) {
                Text(stringResource(R.string.runs_save))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel), color = Pocket.TextSecondary) } },
        containerColor = Pocket.SurfaceHigh,
    )
}

/**
 * "Delete run 2025?": its heard chapters go, History stays. [label] is the run inside a sentence (runLabel);
 * [madeCurrent] the run that becomes current again when the current run is deleted (runLabel too).
 */
@Composable
private fun DeleteRunDialog(run: ReadingRun, label: String, madeCurrent: String?, onDelete: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.runs_delete_title, label), textAlign = TextAlign.Center) },
        text = {
            Text(
                listOfNotNull(stringResource(R.string.runs_delete_body), madeCurrent?.let { stringResource(R.string.runs_delete_made_current, it) }).joinToString(" "),
                style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary,
            )
        },
        confirmButton = {
            TextButton(onClick = onDelete, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) {
                Text(stringResource(R.string.runs_delete_confirm), fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel), color = Pocket.TextSecondary) } },
        icon = { Box(Modifier.size(28.dp).clip(CircleShape).background(runColor(run.color))) },
        containerColor = Pocket.SurfaceHigh,
    )
}

/** A run's name, in the New run and Edit run dialogs. */
@Composable
private fun RunNameField(name: String, onChange: (String) -> Unit, onDone: () -> Unit, modifier: Modifier = Modifier) {
    OutlinedTextField(
        value = name,
        onValueChange = { onChange(it.take(RunNames.MAX_LENGTH)) },
        label = { Text(stringResource(R.string.runs_name)) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = Pocket.Accent, unfocusedBorderColor = Pocket.palette.outline,
            focusedLabelColor = Pocket.Accent, cursorColor = Pocket.Accent,
        ),
        modifier = modifier.fillMaxWidth(),
    )
}

/** The six run colours as a radio group; colours other runs use are dimmed and named in the description. */
@Composable
private fun Swatches(selected: Int, usedBy: Map<Int, String>, onSelect: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().selectableGroup(), horizontalArrangement = Arrangement.SpaceBetween) {
        for (i in 0 until RunColors.COUNT) {
            val color = runColor(i)
            val name = stringResource(colourName(i))
            val description = usedBy[i]?.let { stringResource(R.string.runs_colour_used_by, name, it) } ?: name
            // The whole share of the row (about 44 × 48 dp in a phone dialog) is the touch target.
            Box(
                Modifier.weight(1f).heightIn(min = 48.dp)
                    .selectable(selected = i == selected, role = Role.RadioButton, onClick = { onSelect(i) })
                    .semantics { contentDescription = description },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier.size(40.dp).clip(CircleShape).then(if (i == selected) Modifier.border(2.dp, Pocket.TextPrimary, CircleShape) else Modifier),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        Modifier.size(32.dp).alpha(if (i != selected && usedBy.containsKey(i)) 0.3f else 1f).clip(CircleShape).background(color),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (i == selected) Icon(Icons.Rounded.Check, null, tint = ON_RUN_COLOR, modifier = Modifier.size(20.dp))
                    }
                }
            }
        }
    }
}

private val PLACEHOLDER = Regex("%(\\d)\\\$s")

/** [template] ("Run %1\$s is kept.") with each %n\$s replaced by [args]' n-th text in its style. */
private fun styledFormat(template: String, vararg args: Pair<String, SpanStyle>) = buildAnnotatedString {
    var at = 0
    PLACEHOLDER.findAll(template).forEach { match ->
        append(template.substring(at, match.range.first))
        val arg = args.getOrNull(match.groupValues[1].toInt() - 1)
        if (arg != null) withStyle(arg.second) { append(arg.first) } else append(match.value)
        at = match.range.last + 1
    }
    append(template.substring(at))
}

/** Starts a run with an Undo snackbar ("2027 started. 2026 stays blue."); back to now. */
@Composable
internal fun rememberRunStarter(runs: RunsState): (String, Int) -> Unit {
    val pocket = LocalPocket.current
    val snack = LocalSnackbar.current
    val context = LocalContext.current
    val ending = runs.current
    return remember(ending, pocket, snack) {
        { name, color ->
            val started = pocket.core.runs.startRun(name, color)
            pocket.runView.view = RunView.Current
            snack.later {
                val undo = started.await()
                val message = ending?.let { context.getString(R.string.runs_started, name, it.name, context.getString(colourName(it.color))) }
                    ?: context.getString(R.string.runs_started_first, name)
                snack.show(message, context.getString(R.string.runs_undo)) {
                    snack.later {
                        if (!pocket.core.runs.undoStart(undo).await()) return@later
                        // Its name now (it may have been renamed meanwhile).
                        ending?.let { old ->
                            val name = pocket.core.runs.state.value.runs.firstOrNull { it.id == old.id }?.name ?: old.name
                            snack.show(context.getString(R.string.runs_back_to, name))
                        }
                    }
                }
            }
        }
    }
}

/**
 * Deletes a run ([label]: the run inside a sentence, see runLabel) with an Undo snackbar ("Deleted run 2025").
 * Looking at the deleted run, at the run that is current again, or at a year it emptied, goes back to now.
 */
@Composable
internal fun rememberRunDeleter(): (ReadingRun, String) -> Unit {
    val pocket = LocalPocket.current
    val snack = LocalSnackbar.current
    val context = LocalContext.current
    return remember(pocket, snack) {
        { run, label ->
            val deleting = pocket.core.runs.delete(run.id)
            snack.later {
                val deleted = deleting.await() ?: return@later
                val runs = pocket.core.runs.state.first { state -> state.runs.none { it.id == deleted.runId } }
                val view = pocket.runView.view
                val emptied = view is RunView.Year && runs.yearHeard(view.year, TimeZone.getDefault()).isEmpty()
                if (emptied || view is RunView.Run && (view.id == deleted.runId || view.id == deleted.madeCurrent)) pocket.runView.view = RunView.Current
                snack.show(context.getString(R.string.runs_deleted, label), context.getString(R.string.runs_undo), long = true) {
                    snack.later {
                        if (pocket.core.runs.undoDelete(deleted).await() && deleted.madeCurrent != null) {
                            snack.show(context.getString(R.string.runs_back_to, run.name))
                        }
                    }
                }
            }
        }
    }
}

/** Which Runs window is open on a Bible screen. */
internal enum class RunsWindow { Picker, NewRun }

/** The Runs sheet asked for from outside (What's new › Show me, which opens the Bible tab at its start): [onOpen] opens it. */
@Composable
internal fun RunsRequest(onOpen: () -> Unit) {
    val holder = LocalPocket.current.runView
    LaunchedEffect(holder.runsRequested) {
        if (holder.runsRequested) {
            holder.runsRequested = false
            onOpen()
        }
    }
}

/**
 * The Runs sheet and the New run dialog, for every Bible screen. Starting a run in
 * January answers that year's "Start a new run?" card too.
 */
@Composable
internal fun RunsWindows(window: RunsWindow?, runs: RunsState, onWindow: (RunsWindow?) -> Unit) {
    val pocket = LocalPocket.current
    val startRun = rememberRunStarter(runs)
    // The guided tour's last hint is about the open sheet: it ends with it (also when the sheet closes before the hint shows).
    if (window == RunsWindow.Picker) DisposableEffect(Unit) {
        onDispose { if (pocket.tour.step == TourStep.Sheet) pocket.tour.step = null }
    }
    when (window) {
        RunsWindow.Picker -> RunsSheet(
            runs, pocket.runView.view,
            onView = { pocket.runView.view = it; onWindow(null) },
            onNewRun = { onWindow(RunsWindow.NewRun) },
            onDismiss = { onWindow(null) },
        )
        RunsWindow.NewRun -> NewRunDialog(
            runs,
            onStart = { name, color ->
                startRun(name, color)
                val now = GregorianCalendar()
                if (now.get(Calendar.MONTH) == Calendar.JANUARY) pocket.core.settings.update { it.copy(runOfferYear = now.get(Calendar.YEAR)) }
                onWindow(null)
            },
            onDismiss = { onWindow(null) },
        )
        null -> Unit
    }
}

/** The held chapter's history: every run it was heard in, newest first, with when and in which language. */
@Composable
internal fun ChapterHistory(runs: RunsState, key: Int) {
    val pocket = LocalPocket.current
    val format = rememberDateFormat("dMMMyyyy")
    val locale = locale()
    val history = remember(runs, key) { runs.history(key) }
    SectionTitle(stringResource(R.string.runs_heard_section))
    Column(Modifier.padding(horizontal = 24.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Pocket.SurfaceHigh).padding(vertical = 4.dp)) {
        if (history.isEmpty()) {
            Text(stringResource(R.string.runs_not_heard_any), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary, modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp))
        }
        history.forEach { (run, mark) ->
            val detail = mark.heardAt?.let { at ->
                // Without the language list (offline, first start) only a code like "E" is known: left out.
                val language = mark.language.takeIf { it.isNotEmpty() }?.let { code -> pocket.core.languages.name(code).takeIf { it != code } }
                listOfNotNull(format.format(Date(at)), language?.replaceFirstChar { it.titlecase(locale) }).joinToString(" · ")
            } ?: stringResource(R.string.runs_by_hand)
            Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 9.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                Dot(runColor(run.color), 10.dp)
                Spacer(Modifier.width(12.dp))
                Text(run.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(min = 48.dp, max = 140.dp))
                Spacer(Modifier.width(12.dp))
                Text(detail, style = MaterialTheme.typography.bodyMedium, color = if (run.isCurrent) Pocket.TextPrimary else Pocket.TextSecondary)
            }
        }
    }
}

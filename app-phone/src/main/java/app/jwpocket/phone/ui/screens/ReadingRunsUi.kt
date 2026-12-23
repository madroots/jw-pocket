package app.jwpocket.phone.ui.screens

import android.text.format.DateFormat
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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.DeleteOutline
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.os.ConfigurationCompat
import app.jwpocket.core.data.ReadingRun
import app.jwpocket.core.data.RunColors
import app.jwpocket.core.data.RunNames
import app.jwpocket.core.data.RunsState
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.LocalPocket
import app.jwpocket.phone.ui.LocalSnackbar
import app.jwpocket.phone.ui.RunView
import app.jwpocket.phone.ui.theme.Pocket
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

private const val DAY_MS = 24L * 60 * 60_000
private val TOTAL = RunsState.TOTAL_CHAPTERS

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

/**
 * What a chapter grid draws for the run view: the chapters [heard] (filled in [color]),
 * and in the current run the chapters heard only in the run before ([stripeKeys], a faint
 * stripe in [stripe]'s colour). [legend]: the heard swatch's label (null = "heard").
 */
@Immutable
internal class GridLens(
    val view: RunView,
    val heard: Set<Int>,
    val color: Color,
    val stripe: ReadingRun?,
    val stripeKeys: Set<Int>,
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
                GridLens(view, runs.marks(run.id).keys, runColor(run.color), null, emptySet(), run.name)
            }
            is RunView.Year -> GridLens(view, runs.yearHeard(view.year, zone), yearColor, null, emptySet(), view.year.toString())
            RunView.Current -> null
        } ?: run {
            // The current run (also when the run looked at was deleted meanwhile).
            val heard = runs.currentHeard
            val stripe = runs.stripeRun
            GridLens(
                RunView.Current, heard, runColor(runs.current?.color ?: RunColors.FIRST),
                stripe, stripe?.let { runs.marks(it.id).keys - heard }.orEmpty(), null,
            )
        }
    }
}

@Composable
private fun locale(): Locale = ConfigurationCompat.getLocales(LocalContext.current.resources.configuration)[0] ?: Locale.getDefault()

@Composable
private fun rememberDateFormat(skeleton: String): SimpleDateFormat {
    val locale = locale()
    return remember(locale, skeleton) { SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, skeleton), locale) }
}

@Composable
internal fun Dot(color: Color, size: Dp) {
    Box(Modifier.size(size).clip(CircleShape).background(color))
}

/**
 * Shown above a grid while looking back at a past run or a year: what is shown, and the
 * way back. The whole bar is the button.
 */
@Composable
internal fun LookBackBar(runs: RunsState, lens: GridLens, onBack: () -> Unit, modifier: Modifier = Modifier) {
    val (title, detail) = when (val view = lens.view) {
        is RunView.Run -> {
            val run = runs.runs.firstOrNull { it.id == view.id } ?: return
            stringResource(R.string.runs_viewing_run, runLabel(run)) to "${runs.count(run.id)} / $TOTAL"
        }
        is RunView.Year -> stringResource(R.string.runs_year, view.year) to pluralStringResource(R.plurals.runs_year_chapters, lens.heard.size, lens.heard.size)
        RunView.Current -> return
    }
    val back = stringResource(R.string.runs_back_to_current)
    Box(modifier.fillMaxWidth().background(Pocket.Background).padding(horizontal = 12.dp, vertical = 8.dp)) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).background(Pocket.SurfaceHighest)
                .clickable(onClickLabel = back, role = Role.Button, onClick = onBack)
                .padding(start = 12.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Dot(lens.color, 8.dp)
            Spacer(Modifier.width(6.dp))
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) { append(title) }
                    withStyle(SpanStyle(color = Pocket.TextSecondary)) { append(" · $detail") }
                },
                style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(8.dp))
            Text(
                back, style = MaterialTheme.typography.labelLarge,
                modifier = Modifier.clip(RoundedCornerShape(16.dp)).background(Pocket.TextPrimary.copy(alpha = 0.08f)).padding(horizontal = 12.dp, vertical = 6.dp),
            )
        }
    }
}

/** The Heard box on the Bible tab: the current run's count and name; a tap opens Reading runs. */
@Composable
internal fun RunStat(modifier: Modifier, run: ReadingRun?, count: Int, onClick: () -> Unit) {
    Box(
        modifier.clip(RoundedCornerShape(14.dp)).background(Pocket.SurfaceHigh)
            .clickable(onClickLabel = stringResource(R.string.runs_open), role = Role.Button, onClick = onClick)
            .heightIn(min = 48.dp).padding(horizontal = 12.dp, vertical = 10.dp)
    ) {
        Column {
            Row(verticalAlignment = Alignment.Bottom) {
                Text("$count", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(" / $TOTAL", style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(bottom = 3.dp))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (run != null) {
                    Dot(runColor(run.color), 8.dp)
                    Spacer(Modifier.width(5.dp))
                }
                Text(
                    if (run != null) stringResource(R.string.runs_heard_label, run.name) else stringResource(R.string.bible_heard),
                    style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
        }
        Icon(
            Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = Pocket.TextMuted,
            modifier = Modifier.align(Alignment.TopEnd).size(18.dp),
        )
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
                Pill(stringResource(R.string.runs_start_named, "$year"), tint, onStart)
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
    val days = ((finishedAt - run.startedAt) / DAY_MS).toInt().coerceAtLeast(0) + 1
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
                Pill(stringResource(R.string.runs_start_new), tint, onStart)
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

/** A filled button in a run's colour (dark text: every run colour is light enough). */
@Composable
private fun Pill(label: String, color: Color, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Box(
        modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(50)).background(color)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 18.dp, vertical = 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, color = ON_RUN_COLOR, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private val ON_RUN_COLOR = Color(0xFF14161B)

/**
 * Reading runs: the current run's numbers, the runs before it (tap = look back), the
 * calendar years (tap = every chapter heard that year, any run), and a new run.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun RunsSheet(runs: RunsState, view: RunView, onView: (RunView) -> Unit, onNewRun: () -> Unit, onDismiss: () -> Unit) {
    val pocket = LocalPocket.current
    val context = LocalContext.current
    val snack = LocalSnackbar.current
    var renaming by remember { mutableStateOf<ReadingRun?>(null) }
    var recolouring by remember { mutableStateOf<ReadingRun?>(null) }
    var deleting by remember { mutableStateOf<ReadingRun?>(null) }
    val zone = remember { TimeZone.getDefault() }
    val years = remember(runs) { runs.years(zone).map { it to runs.yearHeard(it, zone).size } }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Pocket.Surface) {
        Column(Modifier.verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 20.dp)) {
            Text(
                stringResource(R.string.runs_title), style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 24.dp).semantics { heading() },
            )
            Text(stringResource(R.string.runs_subtitle), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 4.dp))

            runs.current?.let { current ->
                CurrentRunCard(
                    runs, current, viewing = view == RunView.Current,
                    onView = { onView(RunView.Current) },
                    menu = { RunMenu(current, onRename = { renaming = current }, onRecolour = { recolouring = current }, onNewRun = onNewRun, onDelete = { deleting = current }) },
                )
            }

            if (runs.past.isNotEmpty()) {
                SectionTitle(stringResource(R.string.runs_earlier))
                runs.past.forEach { run ->
                    PastRunRow(
                        runs, run, viewing = view == RunView.Run(run.id), onView = { onView(RunView.Run(run.id)) },
                        menu = { RunMenu(run, onRename = { renaming = run }, onRecolour = { recolouring = run }, onNewRun = null, onDelete = { deleting = run }) },
                    )
                }
            }

            if (years.isNotEmpty()) {
                SectionTitle(stringResource(R.string.runs_by_year))
                FlowRow(
                    Modifier.padding(horizontal = 24.dp).selectableGroup(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    years.forEach { (year, count) -> YearChip(year, count, selected = view == RunView.Year(year)) { onView(RunView.Year(year)) } }
                }
                Text(
                    stringResource(R.string.runs_year_footnote), style = MaterialTheme.typography.bodySmall, color = Pocket.TextMuted,
                    modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 10.dp),
                )
            }

            Row(
                Modifier.padding(start = 16.dp, end = 16.dp, top = 22.dp).fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(50))
                    .background(Pocket.SurfaceHighest).clickable(role = Role.Button, onClick = onNewRun).padding(13.dp),
                horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Add, null, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.runs_start_new), style = MaterialTheme.typography.labelLarge)
            }
        }
    }

    renaming?.let { run ->
        RenameDialog(run, onDismiss = { renaming = null }) { name -> pocket.core.runs.rename(run.id, name); renaming = null }
    }
    recolouring?.let { run ->
        ColourDialog(runs, run, onDismiss = { recolouring = null }) { color -> pocket.core.runs.recolor(run.id, color); recolouring = null }
    }
    deleting?.let { run ->
        val count = runs.count(run.id)
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(stringResource(R.string.runs_delete_title, run.name)) },
            text = {
                Text(
                    listOfNotNull(
                        pluralStringResource(R.plurals.runs_delete_body, count, count),
                        stringResource(R.string.runs_delete_current).takeIf { run.isCurrent },
                        stringResource(R.string.runs_delete_others),
                    ).joinToString(" ")
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    deleting = null
                    val deleted = pocket.core.runs.delete(run.id)
                    // The sheet closes so the app's Undo snackbar shows (and outlives it).
                    if (view == RunView.Run(run.id)) onView(RunView.Current) else onDismiss()
                    val message = context.getString(R.string.runs_deleted, run.name)
                    snack.later {
                        val undo = deleted.await() ?: return@later
                        snack.show(message, context.getString(R.string.runs_undo)) { snack.later { pocket.core.runs.restore(undo).await() } }
                    }
                }) { Text(stringResource(R.string.runs_delete_confirm), color = Pocket.palette.error) }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(R.string.common_cancel)) } },
            containerColor = Pocket.SurfaceHigh,
        )
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text.uppercase(), style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted,
        modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 20.dp, bottom = 8.dp).semantics { heading() },
    )
}

@Composable
private fun CurrentRunCard(runs: RunsState, run: ReadingRun, viewing: Boolean, onView: () -> Unit, menu: @Composable () -> Unit) {
    val format = rememberDateFormat("dMMMyyyy")
    val monthYear = rememberDateFormat("MMMyyyy")
    val locale = locale()
    val now = remember { System.currentTimeMillis() }
    val count = runs.count(run.id)
    val days = ((now - run.startedAt) / DAY_MS).toInt().coerceAtLeast(0) + 1
    val perDay = count.toDouble() / days
    val color = runColor(run.color)
    val weekAgo = now - 7 * DAY_MS
    Column(
        Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Pocket.SurfaceHigh)
            .selectable(selected = viewing, onClick = onView).padding(start = 16.dp, top = 8.dp, bottom = 14.dp, end = 8.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                Dot(color, 12.dp)
                Spacer(Modifier.width(8.dp))
                Text(run.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                Chip(stringResource(if (viewing) R.string.runs_current else R.string.runs_current_tap), strong = viewing)
            }
            menu()
        }
        Text(stringResource(R.string.runs_started_day, format.format(Date(run.startedAt)), days), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
        Row(Modifier.padding(top = 10.dp, end = 8.dp), verticalAlignment = Alignment.Bottom) {
            Text("$count", fontSize = 28.sp, fontWeight = FontWeight.Bold)
            Text(pluralStringResource(R.plurals.runs_of_chapters, TOTAL, TOTAL), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary, modifier = Modifier.padding(start = 5.dp, bottom = 4.dp).weight(1f))
            Text(stringResource(R.string.common_percent, count * 100 / TOTAL), style = MaterialTheme.typography.titleSmall, color = Pocket.TextSecondary, modifier = Modifier.padding(bottom = 4.dp))
        }
        Box(Modifier.padding(top = 8.dp, end = 8.dp).fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(Pocket.SurfaceHighest)) {
            Box(Modifier.fillMaxWidth(count.toFloat() / TOTAL).height(6.dp).background(color))
        }
        val finish = when {
            count >= TOTAL -> stringResource(R.string.runs_done)
            perDay > 0 -> monthYear.format(Date(now + ((TOTAL - count) / perDay * DAY_MS).toLong()))
            else -> "—"
        }
        Row(Modifier.padding(top = 12.dp, end = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MiniStat(Modifier.weight(1f), "${runs.heardSince(run.id, weekAgo)}", stringResource(R.string.runs_this_week))
            MiniStat(Modifier.weight(1f), String.format(locale, "%.1f", perDay), stringResource(R.string.runs_a_day))
            MiniStat(Modifier.weight(1f), finish, stringResource(if (count >= TOTAL) R.string.runs_whole_bible else R.string.runs_finish_pace))
        }
    }
}

@Composable
private fun Chip(text: String, strong: Boolean) {
    Text(
        text, style = MaterialTheme.typography.labelSmall, color = if (strong) Pocket.TextPrimary else Pocket.TextSecondary, maxLines = 1,
        modifier = Modifier.padding(start = 8.dp).clip(RoundedCornerShape(8.dp))
            .background(Pocket.TextPrimary.copy(alpha = if (strong) 0.14f else 0.07f)).padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

@Composable
private fun MiniStat(modifier: Modifier, value: String, label: String) {
    Column(modifier.clip(RoundedCornerShape(12.dp)).background(Pocket.Surface).padding(horizontal = 10.dp, vertical = 8.dp).semantics(mergeDescendants = true) {}) {
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1)
        Text(label, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, fontSize = 11.5.sp, lineHeight = 15.sp)
    }
}

@Composable
private fun PastRunRow(runs: RunsState, run: ReadingRun, viewing: Boolean, onView: () -> Unit, menu: @Composable () -> Unit) {
    val count = runs.count(run.id)
    val complete = count >= TOTAL
    val full = rememberDateFormat("dMMMyyyy")
    val short = rememberDateFormat("dMMM")
    val end = run.endedAt ?: run.startedAt
    val zone = remember { TimeZone.getDefault() }
    val sameYear = RunsState.yearOf(run.startedAt, zone) == RunsState.yearOf(end, zone)
    val dates = "${(if (sameYear) short else full).format(Date(run.startedAt))} – ${full.format(Date(end))}"
    Row(
        Modifier.fillMaxWidth().selectable(selected = viewing, onClick = onView).heightIn(min = 56.dp).padding(start = 24.dp, end = 8.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RunSwatch(runColor(run.color), count.toFloat() / TOTAL)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(run.name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                if (viewing) Chip(stringResource(R.string.runs_viewing), strong = true)
            }
            Text(
                "$dates · " + if (complete) stringResource(R.string.runs_whole_bible) else "$count / $TOTAL",
                style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary,
            )
        }
        Text(stringResource(R.string.common_percent, count * 100 / TOTAL), style = MaterialTheme.typography.titleSmall, color = Pocket.TextSecondary)
        menu()
    }
}

/** A past run: a ring as far as it got, or a filled circle with a check when the whole Bible was heard. */
@Composable
private fun RunSwatch(color: Color, fraction: Float) {
    if (fraction >= 1f) {
        Box(Modifier.size(28.dp).clip(CircleShape).background(color), contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Check, null, tint = ON_RUN_COLOR, modifier = Modifier.size(16.dp))
        }
    } else {
        val track = Pocket.SurfaceHighest
        Canvas(Modifier.size(28.dp)) {
            val stroke = 4.dp.toPx()
            val arc = Size(size.width - stroke, size.height - stroke)
            val topLeft = Offset(stroke / 2, stroke / 2)
            drawArc(track, 0f, 360f, false, topLeft, arc, style = Stroke(stroke))
            drawArc(color, -90f, 360f * fraction.coerceAtLeast(0.04f), false, topLeft, arc, style = Stroke(stroke))
        }
    }
}

@Composable
private fun YearChip(year: Int, count: Int, selected: Boolean, onClick: () -> Unit) {
    val description = pluralStringResource(R.plurals.runs_year_description, count, count, year)
    Column(
        Modifier.heightIn(min = 48.dp).widthIn(min = 64.dp).clip(RoundedCornerShape(10.dp))
            .then(if (selected) Modifier.background(Pocket.SurfaceHighest) else Modifier.border(1.dp, Pocket.palette.outline, RoundedCornerShape(10.dp)))
            .selectable(selected = selected, onClick = onClick)
            .semantics(mergeDescendants = true) { contentDescription = description }
            .padding(horizontal = 14.dp, vertical = 7.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("$year", style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Medium)
        Text("$count", style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted)
    }
}

/** ⋮ of a run: rename, colour, (current run) end it and start a new one, delete. */
@Composable
private fun RunMenu(run: ReadingRun, onRename: () -> Unit, onRecolour: () -> Unit, onNewRun: (() -> Unit)?, onDelete: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }) {
            Icon(Icons.Rounded.MoreVert, stringResource(R.string.runs_more_options, run.name), tint = Pocket.TextSecondary)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, containerColor = Pocket.SurfaceHighest) {
            DropdownMenuItem(text = { Text(stringResource(R.string.runs_rename)) }, leadingIcon = { Icon(Icons.Rounded.Edit, null) }, onClick = { open = false; onRename() })
            DropdownMenuItem(text = { Text(stringResource(R.string.runs_change_colour)) }, leadingIcon = { Icon(Icons.Rounded.Palette, null) }, onClick = { open = false; onRecolour() })
            if (onNewRun != null) DropdownMenuItem(text = { Text(stringResource(R.string.runs_end_and_start)) }, leadingIcon = { Icon(Icons.Rounded.Flag, null) }, onClick = { open = false; onNewRun() })
            DropdownMenuItem(
                text = { Text(stringResource(R.string.runs_delete), color = Pocket.palette.error) },
                leadingIcon = { Icon(Icons.Rounded.DeleteOutline, null, tint = Pocket.palette.error) },
                onClick = { open = false; onDelete() },
            )
        }
    }
}

@Composable
private fun NameField(name: String, onChange: (String) -> Unit, modifier: Modifier = Modifier, onDone: () -> Unit = {}) {
    OutlinedTextField(
        value = name,
        onValueChange = { onChange(it.take(RunNames.MAX_LENGTH)) },
        label = { Text(stringResource(R.string.runs_name)) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        keyboardActions = androidx.compose.foundation.text.KeyboardActions(onDone = { onDone() }),
        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = Pocket.TextSecondary, unfocusedBorderColor = Pocket.palette.outline, focusedLabelColor = Pocket.TextSecondary),
        modifier = modifier.fillMaxWidth(),
    )
}

@Composable
private fun RenameDialog(run: ReadingRun, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    var name by rememberSaveable { mutableStateOf(run.name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.runs_rename_title)) },
        text = { NameField(name, { name = it }, onDone = { if (name.isNotBlank()) onSave(name) }) },
        confirmButton = { TextButton(onClick = { onSave(name) }, enabled = name.isNotBlank()) { Text(stringResource(R.string.runs_save), color = Pocket.Accent) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
        containerColor = Pocket.SurfaceHigh,
    )
}

@Composable
private fun ColourDialog(runs: RunsState, run: ReadingRun, onDismiss: () -> Unit, onSave: (Int) -> Unit) {
    var pick by rememberSaveable { mutableIntStateOf(run.color) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.runs_colour_of, run.name)) },
        text = { Swatches(pick, usedBy(runs, except = run), circle = 34.dp) { pick = it } },
        confirmButton = { TextButton(onClick = { onSave(pick) }) { Text(stringResource(R.string.runs_save), color = Pocket.Accent) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
        containerColor = Pocket.SurfaceHigh,
    )
}

/** Colour index -> the run using it (newest first wins), to label the swatches. */
private fun usedBy(runs: RunsState, except: ReadingRun? = null): Map<Int, String> =
    runs.runs.filter { it.id != except?.id }.associate { it.color to it.name }

/** The six run colours as a radio group; colours in use are labelled with their run. */
@Composable
private fun Swatches(selected: Int, usedBy: Map<Int, String>, circle: Dp = 40.dp, onSelect: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().selectableGroup(), horizontalArrangement = Arrangement.SpaceBetween) {
        for (i in 0 until RunColors.COUNT) {
            val color = runColor(i)
            val name = stringResource(colourName(i))
            val description = usedBy[i]?.let { stringResource(R.string.runs_colour_used_by, name, it) } ?: name
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.width(48.dp)) {
                Box(
                    Modifier.size(48.dp).clip(CircleShape)
                        .selectable(selected = i == selected, role = Role.RadioButton, onClick = { onSelect(i) })
                        .semantics { contentDescription = description }
                        .then(if (i == selected) Modifier.border(2.dp, color, CircleShape) else Modifier),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(Modifier.size(circle).clip(CircleShape).background(color), contentAlignment = Alignment.Center) {
                        if (i == selected) Icon(Icons.Rounded.Check, null, tint = ON_RUN_COLOR, modifier = Modifier.size(22.dp))
                    }
                }
                Text(
                    usedBy[i].orEmpty(), fontSize = 10.sp, color = Pocket.TextMuted, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    // Already in the swatch's description.
                    modifier = Modifier.padding(top = 2.dp).clearAndSetSemantics {},
                )
            }
        }
    }
}

/**
 * Start a new run: name (this year by default), colour (the first one no run uses),
 * whether the run that ends shows faintly. [onStart] gets the choices.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun NewRunSheet(runs: RunsState, onStart: (name: String, color: Int, showPrevious: Boolean) -> Unit, onDismiss: () -> Unit) {
    val year = remember { Calendar.getInstance().get(Calendar.YEAR) }
    var name by rememberSaveable { mutableStateOf(runs.defaultName(year)) }
    var color by rememberSaveable { mutableIntStateOf(runs.nextColor()) }
    val ending = runs.current
    var faint by rememberSaveable { mutableStateOf(ending?.showPrevious ?: true) }
    // After a whole Bible every chapter would get the line: the choice means nothing then.
    val canStripe = ending != null && !runs.isComplete(ending.id)
    val start = { onStart(name.trim().ifEmpty { runs.defaultName(year) }, color, faint) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Pocket.Surface) {
        Column(Modifier.verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 16.dp)) {
            Text(
                stringResource(R.string.runs_start_new), style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 24.dp).semantics { heading() },
            )
            NameField(name, { name = it }, Modifier.padding(start = 24.dp, end = 24.dp, top = 14.dp))
            SectionTitle(stringResource(R.string.runs_colour))
            Box(Modifier.padding(horizontal = 20.dp)) { Swatches(color, usedBy(runs)) { color = it } }
            if (canStripe) {
                val ink = stringResource(colourName(ending!!.color))
                Row(
                    Modifier.fillMaxWidth().toggleable(value = faint, role = Role.Switch, onValueChange = { faint = it })
                        .padding(start = 24.dp, end = 24.dp, top = 18.dp, bottom = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(R.string.runs_show_last), style = MaterialTheme.typography.bodyLarge)
                        Text(stringResource(R.string.runs_show_last_detail, ending.name, ink), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
                    }
                    Spacer(Modifier.width(16.dp))
                    Switch(checked = faint, onCheckedChange = null, colors = SwitchDefaults.colors(checkedTrackColor = Pocket.Accent))
                }
            }
            if (ending != null) {
                val endingColor = runColor(ending.color)
                val ink = stringResource(colourName(ending.color))
                Text(
                    styledFormat(
                        stringResource(R.string.runs_counter_note),
                        ending.name to SpanStyle(color = Pocket.TextPrimary, fontWeight = FontWeight.SemiBold),
                        ink to SpanStyle(color = runInk(endingColor), fontWeight = FontWeight.SemiBold),
                    ),
                    style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary,
                    modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 16.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp))
                        .background(Pocket.SurfaceHigh).padding(horizontal = 14.dp, vertical = 12.dp),
                )
            }
            Pill(
                if (name.isBlank()) stringResource(R.string.runs_start_run) else stringResource(R.string.runs_start_named, name.trim()),
                runColor(color), start, Modifier.padding(start = 24.dp, end = 24.dp, top = 18.dp).fillMaxWidth(),
            )
            TextButton(onClick = onDismiss, modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 6.dp).heightIn(min = 48.dp)) {
                Text(stringResource(R.string.common_cancel), color = Pocket.TextSecondary)
            }
        }
    }
}

private val PLACEHOLDER = Regex("%(\\d)\\\$s")

/** [template] ("Chapters from %1\$s stay %2\$s.") with each %n\$s replaced by [args]' n-th text in its style. */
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

/** Starts a run with an Undo snackbar ("2027 started. 2026 stays blue."); back to the current run's grid. */
@Composable
internal fun rememberRunStarter(runs: RunsState): (String, Int, Boolean) -> Unit {
    val pocket = LocalPocket.current
    val snack = LocalSnackbar.current
    val context = LocalContext.current
    val ending = runs.current
    return remember(ending, pocket, snack) {
        { name, color, faint ->
            val started = pocket.core.runs.startRun(name, color, faint)
            pocket.runView.view = RunView.Current
            snack.later {
                val undo = started.await()
                val message = ending?.let { context.getString(R.string.runs_started, name, it.name, context.getString(colourName(it.color))) }
                    ?: context.getString(R.string.runs_started_first, name)
                snack.show(message, context.getString(R.string.runs_undo)) {
                    snack.later {
                        pocket.core.runs.undoStart(undo).await()
                        ending?.let { snack.show(context.getString(R.string.runs_back_to, it.name)) }
                    }
                }
            }
        }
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

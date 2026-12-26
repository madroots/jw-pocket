package app.jwpocket.phone.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.screens.locale
import app.jwpocket.phone.ui.screens.runColor
import app.jwpocket.phone.ui.theme.Pocket

/** What "Show me" on a What's new card opens. */
internal enum class FeatureAction {
    /** The Bible tab, with the guided tour to its Reading cycles ([RunsTour]). */
    BibleRuns,
}

/**
 * A feature greeted once with a What's new card: its [key] (saved once seen, so never reuse one; no commas),
 * a picture ([art]), a [title], two or three short [lines], and what "Show me" opens
 * ([action]; null = only Got it).
 */
@Immutable
internal class FeatureNews(
    val key: String,
    val art: @Composable () -> Unit,
    @StringRes val title: Int,
    /** String resources. */
    val lines: List<Int>,
    val action: FeatureAction? = null,
)

/**
 * Every What's new card, oldest first. A new feature: one more entry here, its strings in
 * strings_whats_new.xml (every language), and its action in [FeatureAction] if it has one.
 */
internal val FEATURE_NEWS = listOf(
    FeatureNews(
        // Not "runs": the test builds before the rename showed that card, and this one (with the tour) must show again.
        key = "reading_cycles",
        art = { RunsArt() },
        title = R.string.whats_new_runs_title,
        lines = listOf(R.string.whats_new_runs_line1, R.string.whats_new_runs_line2, R.string.whats_new_runs_line3),
        action = FeatureAction.BibleRuns,
    ),
)

/**
 * The first What's new card not seen yet, once [enabled] (the launch animation is over and no other
 * window asks first). Show me, "I'll explore it myself" or Back puts it away for good. A fresh install has nothing
 * new: every card counts as seen from its first start.
 */
@Composable
internal fun WhatsNew(enabled: Boolean, onAction: (FeatureAction) -> Unit) {
    val pocket = LocalPocket.current
    val settings = pocket.core.settings
    val seen by settings.settings.collectAsState()
    val context = LocalContext.current
    // Nothing saved yet and never updated: a fresh install (an old version where nobody ever changed a setting saves nothing either).
    val fresh = remember {
        settings.firstRun && context.packageManager.getPackageInfo(context.packageName, 0).let { it.firstInstallTime == it.lastUpdateTime }
    }
    LaunchedEffect(Unit) {
        if (fresh) settings.markFeaturesSeen(FEATURE_NEWS.map { it.key })
    }
    if (!enabled || fresh) return
    val news = FEATURE_NEWS.firstOrNull { it.key !in seen.featuresSeen } ?: return
    WhatsNewCard(
        news,
        onContinue = { settings.markFeaturesSeen(listOf(news.key)) },
        onAction = { action -> settings.markFeaturesSeen(listOf(news.key)); onAction(action) },
    )
}

/** One card: the picture, "New", the title, its lines; Show me (big) and "I'll explore it myself", or just Got it. */
@Composable
private fun WhatsNewCard(news: FeatureNews, onContinue: () -> Unit, onAction: (FeatureAction) -> Unit) {
    // Back closes it like "I'll explore it myself".
    Dialog(onDismissRequest = onContinue, properties = DialogProperties(dismissOnClickOutside = false, usePlatformDefaultWidth = false)) {
        Column(
            Modifier.padding(24.dp).widthIn(max = 420.dp).fillMaxWidth().clip(RoundedCornerShape(28.dp)).background(Pocket.SurfaceHigh)
                .verticalScroll(rememberScrollState()).padding(start = 24.dp, end = 24.dp, top = 28.dp, bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            news.art()
            Spacer(Modifier.height(18.dp))
            Text(
                stringResource(R.string.whats_new_label).uppercase(locale()), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold,
                color = Pocket.OnAccent,
                modifier = Modifier.clip(RoundedCornerShape(50)).background(Pocket.Accent).padding(horizontal = 10.dp, vertical = 3.dp),
            )
            Spacer(Modifier.height(10.dp))
            Text(
                stringResource(news.title), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold,
                color = Pocket.TextPrimary, textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() },
            )
            Spacer(Modifier.height(14.dp))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                news.lines.forEachIndexed { i, line ->
                    Row {
                        Box(Modifier.padding(top = 6.dp).size(8.dp).clip(CircleShape).background(runColor(LINE_COLORS[i % LINE_COLORS.size])))
                        Spacer(Modifier.width(12.dp))
                        Text(stringResource(line), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary)
                    }
                }
            }
            Spacer(Modifier.height(24.dp))
            val action = news.action
            Button(
                onClick = { if (action != null) onAction(action) else onContinue() },
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
                colors = ButtonDefaults.buttonColors(containerColor = Pocket.Accent, contentColor = Pocket.OnAccent),
                shape = RoundedCornerShape(14.dp),
            ) { Text(stringResource(if (action != null) R.string.whats_new_show_me else R.string.tour_done), textAlign = TextAlign.Center) }
            if (action != null) {
                TextButton(onClick = onContinue, modifier = Modifier.padding(top = 4.dp).fillMaxWidth().heightIn(min = 48.dp)) {
                    Text(stringResource(R.string.whats_new_explore_myself), color = Pocket.Accent, textAlign = TextAlign.Center)
                }
            }
        }
    }
}

/** The bullets of a card's lines take run colours: blue, green, yellow. */
private val LINE_COLORS = intArrayOf(2, 1, 0)

/** Runs: three rings in run colours, each a run part way round, with the run flag in the middle. */
@Composable
private fun RunsArt() {
    val track = Pocket.SurfaceHighest
    val rings = listOf(runColor(2) to 0.82f, runColor(1) to 0.58f, runColor(0) to 0.34f)
    Box(Modifier.size(112.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val stroke = 9.dp.toPx()
            val gap = 4.dp.toPx()
            rings.forEachIndexed { i, (color, fraction) ->
                val inset = stroke / 2 + i * (stroke + gap)
                val arc = Size(size.width - 2 * inset, size.height - 2 * inset)
                val topLeft = Offset(inset, inset)
                drawArc(track, 0f, 360f, false, topLeft, arc, style = Stroke(stroke))
                drawArc(color, -90f, 360f * fraction, false, topLeft, arc, style = Stroke(stroke, cap = StrokeCap.Round))
            }
        }
        Icon(Icons.Rounded.Flag, null, tint = Pocket.TextPrimary, modifier = Modifier.size(24.dp))
    }
}

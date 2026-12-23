package app.jwpocket.phone.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.stateDescription
import app.jwpocket.core.data.RunsState
import app.jwpocket.phone.ui.LocalSnackbar
import app.jwpocket.phone.ui.RunView
import java.util.Calendar
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.semantics.semantics
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.RemoveDone
import androidx.compose.material.icons.rounded.Replay
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import app.jwpocket.core.util.formatClock
import app.jwpocket.media.download.DownloadItem
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.CloudOff
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.jwpocket.core.data.BibleBook
import app.jwpocket.core.data.BibleChapter
import app.jwpocket.core.data.BibleProgress
import app.jwpocket.core.data.WatchState
import app.jwpocket.core.data.key
import app.jwpocket.core.model.Video
import app.jwpocket.core.util.formatBytes
import app.jwpocket.core.util.formatDuration
import app.jwpocket.core.util.formatTimeLeft
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.LocalPocket
import app.jwpocket.phone.ui.LocalVideoActions
import app.jwpocket.phone.ui.isLargeScreen
import app.jwpocket.phone.ui.components.EmptyState
import app.jwpocket.phone.ui.theme.Pocket

/** The books of the Bible in the Bible language; null while loading. */
@Composable
private fun rememberBooks(): Pair<List<BibleBook>?, Boolean> {
    val pocket = LocalPocket.current
    val settings by pocket.core.settings.settings.collectAsState()
    val language = settings.bibleLanguageCode
    var books by remember(language) { mutableStateOf(pocket.core.bible.loadedBooks(language)) }
    var failed by remember(language) { mutableStateOf(false) }
    LaunchedEffect(language) {
        if (books == null) {
            books = pocket.core.bible.books(language)
            failed = books == null
        }
    }
    return books to failed
}

/**
 * The Bible tab: carry on where you stopped, how far you've come, and the
 * books of the Hebrew-Aramaic and Greek Scriptures with their progress.
 */
@Composable
fun BibleScreen(contentPadding: PaddingValues, onOpenBook: (Int) -> Unit) {
    val pocket = LocalPocket.current
    val (books, failed) = rememberBooks()
    val states by pocket.core.progress.states.collectAsState()
    val runs by pocket.core.runs.state.collectAsState()
    val settings by pocket.core.settings.settings.collectAsState()
    val lens = rememberGridLens(runs, pocket.runView.view)
    val heard = runs.currentHeard
    val current = runs.current
    val playback by pocket.media.player.nowPlaying.collectAsState()
    val all = remember(books) { books.orEmpty().flatMap { it.chapters } }
    val next = remember(states, all, heard) { BibleProgress.next(states, all, heard) }
    // Counted once per progress change (not by each tile on every redraw); a tile whose numbers stay the same isn't redrawn.
    val bookProgress = remember(states, books, lens) { books.orEmpty().associate { it.number to BookProgress.of(it, states, lens) } }
    val weekAgo = remember { System.currentTimeMillis() - 7L * 24 * 60 * 60_000 }
    val heardThisWeek = remember(runs) { current?.let { runs.heardSince(it.id, weekAgo) } ?: 0 }
    var greek by rememberSaveable { mutableStateOf<Boolean?>(null) }
    val showGreek = greek ?: ((next?.first?.book ?: 1) > 39)
    var sheet by rememberSaveable { mutableStateOf<String?>(null) }
    val startRun = rememberRunStarter(runs)
    // A new run is offered only twice: when the whole Bible is heard, and in January (once a year).
    val now = remember { Calendar.getInstance() }
    val year = now.get(Calendar.YEAR)
    val complete = current != null && runs.isComplete(current.id) && settings.runCompleteSeen != current.id
    val newYear = current != null && !complete && now.get(Calendar.MONTH) == Calendar.JANUARY && settings.runOfferYear != year &&
        RunsState.yearOf(current.startedAt, now.timeZone) < year && runs.runs.none { it.name == "$year" }

    Column(Modifier.fillMaxSize()) {
        if (!lens.isCurrent) LookBackBar(runs, lens, onBack = { pocket.runView.view = RunView.Current }, Modifier.statusBarsPadding())
        LazyVerticalGrid(
            // Phones: three books a row. Large screens: as many as fit.
            columns = if (isLargeScreen()) GridCells.Adaptive(180.dp) else GridCells.Fixed(3),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = contentPadding.calculateBottomPadding() + 16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth().weight(1f),
        ) {
            full {
                Column((if (lens.isCurrent) Modifier.statusBarsPadding() else Modifier).padding(top = 16.dp)) {
                    Text(stringResource(R.string.nav_bible), style = MaterialTheme.typography.headlineMedium)
                    Text(stringResource(R.string.bible_translation), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
                }
            }
            when {
                books == null && failed -> full { EmptyState(Icons.Rounded.CloudOff, stringResource(R.string.bible_error), "") }
                books == null -> full { Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Pocket.Accent) } }
                else -> {
                    if (complete) full {
                        CompleteCard(
                            // Chapters marked by hand have no date: the last one heard with a date is the end.
                            current!!, finishedAt = runs.lastHeardAt(current.id) ?: current.startedAt,
                            onStart = { sheet = SHEET_NEW_RUN }, onDismiss = { pocket.core.settings.update { it.copy(runCompleteSeen = current.id) } },
                        )
                    } else next?.let { (chapter, position) -> full { ContinueCard(chapter, position, states, all, playback.videoId == chapter.id && playback.isPlaying) } }
                    if (newYear) full {
                        NewYearCard(
                            year, current!!, runs.nextColor(),
                            onStart = { sheet = SHEET_NEW_RUN },
                            onDismiss = { pocket.core.settings.update { it.copy(runOfferYear = year) } },
                        )
                    }
                    full {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            RunStat(Modifier.weight(1f), current, current?.let { runs.count(it.id) } ?: 0) { sheet = SHEET_RUNS }
                            Stat(Modifier.weight(1f), "$heardThisWeek", null, stringResource(R.string.bible_this_week))
                        }
                    }
                    full {
                        Segmented(
                            listOf(stringResource(R.string.bible_hebrew), stringResource(R.string.bible_greek)),
                            selected = if (showGreek) 1 else 0,
                            onSelect = { greek = it == 1 },
                            modifier = Modifier.padding(vertical = 4.dp),
                        )
                    }
                    val shown = books.filter { it.hebrewAramaic != showGreek }
                    items(shown, key = { it.number }) { book ->
                        val progress = bookProgress[book.number] ?: BookProgress.NONE
                        BookTile(book, progress.heard, progress.started, runInk(lens.color)) { onOpenBook(book.number) }
                    }
                }
            }
        }
    }

    when (sheet) {
        SHEET_RUNS -> RunsSheet(
            runs, pocket.runView.view,
            onView = { pocket.runView.view = it; sheet = null },
            onNewRun = { sheet = SHEET_NEW_RUN },
            onDismiss = { sheet = null },
        )
        SHEET_NEW_RUN -> NewRunSheet(
            runs,
            onStart = { name, color, faint ->
                startRun(name, color, faint)
                if (now.get(Calendar.MONTH) == Calendar.JANUARY) pocket.core.settings.update { it.copy(runOfferYear = year) }
                sheet = null
            },
            onDismiss = { sheet = null },
        )
    }
}

private const val SHEET_RUNS = "runs"
private const val SHEET_NEW_RUN = "new-run"

private fun LazyGridScope.full(content: @Composable () -> Unit) = item(span = { GridItemSpan(maxLineSpan) }) { content() }

@Composable
private fun ContinueCard(chapter: BibleChapter, positionMs: Long, states: Map<String, WatchState>, all: List<BibleChapter>, playing: Boolean) {
    val pocket = LocalPocket.current
    val actions = LocalVideoActions.current
    val context = LocalContext.current
    val started = states.isNotEmpty() && all.any { states[it.id] != null }
    val play = {
        if (pocket.media.player.state.value.video?.id == chapter.id) pocket.media.player.togglePlay()
        else actions.play(chapter.video, all.map { it.video }, false)
    }
    Column(
        Modifier.padding(top = 16.dp).fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Pocket.SurfaceHigh)
            .clickable(onClick = play).padding(16.dp)
    ) {
        Text(
            stringResource(if (started) R.string.bible_continue else R.string.bible_start).uppercase(),
            style = MaterialTheme.typography.labelSmall, color = Pocket.Accent, fontWeight = FontWeight.SemiBold,
        )
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 6.dp)) {
            Column(Modifier.weight(1f)) {
                Text(chapter.video.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                val verse = chapter.verseAt(positionMs)
                Text(
                    stringResource(R.string.bible_verse_of, verse, chapter.verseCount) +
                        if (positionMs > 0) " · " + formatTimeLeft(context, chapter.video.durationMs - positionMs) else "",
                    style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary,
                )
            }
            Box(Modifier.size(48.dp).clip(CircleShape).background(Pocket.Accent), contentAlignment = Alignment.Center) {
                Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, stringResource(if (playing) R.string.common_pause else R.string.common_play), tint = Pocket.OnAccent)
            }
        }
        if (positionMs > 0 && chapter.video.durationMs > 0) {
            Spacer(Modifier.height(12.dp))
            Box(Modifier.fillMaxWidth().height(4.dp).clip(RoundedCornerShape(2.dp)).background(Pocket.SurfaceHighest)) {
                Box(Modifier.fillMaxWidth((positionMs.toFloat() / chapter.video.durationMs).coerceIn(0f, 1f)).height(4.dp).background(Pocket.Accent))
            }
        }
    }
}

@Composable
private fun Stat(modifier: Modifier, value: String, of: String?, label: String) {
    Column(modifier.clip(RoundedCornerShape(14.dp)).background(Pocket.SurfaceHigh).padding(horizontal = 12.dp, vertical = 10.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            if (of != null) Text(" $of", style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.padding(bottom = 3.dp))
        }
        Text(label, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
    }
}

/** How far a book is: chapters heard, and whether any is heard or started. */
private data class BookProgress(val heard: Int, val started: Boolean) {
    companion object {
        val NONE = BookProgress(0, false)

        /** In [lens]: what it shows as heard; started chapters only count for the current run. */
        fun of(book: BibleBook, states: Map<String, WatchState>, lens: GridLens): BookProgress {
            val heard = book.chapters.count { it.key in lens.heard }
            return BookProgress(heard, heard > 0 || (lens.isCurrent && book.chapters.any { states[it.id]?.canResume == true }))
        }
    }
}

@Composable
private fun BookTile(book: BibleBook, heard: Int, started: Boolean, ink: Color, onClick: () -> Unit) {
    // The check and the ring only show; TalkBack says how far the book is in the run shown.
    val progress = when {
        heard > 0 -> stringResource(R.string.bible_book_progress, heard, book.chapters.size)
        started -> stringResource(R.string.bible_legend_started)
        else -> null
    }
    Box(
        Modifier.fillMaxWidth().height(72.dp).clip(RoundedCornerShape(12.dp)).background(Pocket.SurfaceHigh).clickable(onClick = onClick)
            .semantics(mergeDescendants = true) { progress?.let { stateDescription = it } }.padding(8.dp)
    ) {
        Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(book.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(pluralStringResource(R.plurals.bible_chapters, book.chapters.size, book.chapters.size), style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted)
        }
        when {
            heard == book.chapters.size -> Icon(Icons.Rounded.CheckCircle, null, tint = ink, modifier = Modifier.align(Alignment.TopEnd).size(14.dp))
            started -> ProgressRing(heard.toFloat() / book.chapters.size, ink, Modifier.align(Alignment.TopEnd).size(14.dp))
        }
    }
}

@Composable
private fun ProgressRing(fraction: Float, color: Color, modifier: Modifier) {
    Canvas(modifier) {
        val stroke = 2.5.dp.toPx()
        val arc = Size(size.width - stroke, size.height - stroke)
        val topLeft = Offset(stroke / 2, stroke / 2)
        drawArc(Pocket.SurfaceHighest, 0f, 360f, false, topLeft, arc, style = Stroke(stroke))
        drawArc(color, -90f, 360f * fraction.coerceAtLeast(0.06f), false, topLeft, arc, style = Stroke(stroke))
    }
}

/**
 * One book: every chapter at a glance, the chapter to continue with, and
 * "Download all". Each mark means one thing: a filled tile with a check is
 * heard, a bar along the bottom shows how far a started chapter got, a small
 * arrow is downloaded, moving bars are playing now. Hold a chapter for more.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BibleBookScreen(bookNumber: Int, contentPadding: PaddingValues) {
    val pocket = LocalPocket.current
    val actions = LocalVideoActions.current
    val context = LocalContext.current
    val (books, _) = rememberBooks()
    val book = books?.firstOrNull { it.number == bookNumber }
    val states by pocket.core.progress.states.collectAsState()
    val runs by pocket.core.runs.state.collectAsState()
    val heardKeys = runs.currentHeard
    val lens = rememberGridLens(runs, pocket.runView.view)
    val playback by pocket.media.player.nowPlaying.collectAsState()
    val downloads by pocket.media.downloads.items.collectAsState()
    var confirmDownload by remember { mutableStateOf(false) }
    var options by remember { mutableStateOf<BibleChapter?>(null) }
    if (book == null) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = Pocket.Accent) }
        return
    }
    val all = remember(books) { books.flatMap { it.chapters }.map { it.video } }
    val heard = book.chapters.count { it.key in lens.heard }
    // Continue with what was heard last in this book (in the current run, also while looking back); once it's all heard, the next book.
    val resume = BibleProgress.next(states, book.chapters, heardKeys)
    val nextBook = books.getOrNull(books.indexOf(book) + 1)?.chapters?.firstOrNull()
    val target = resume?.first ?: nextBook ?: book.chapters.first()
    val label = when {
        resume != null && resume.second > 0 ->
            stringResource(R.string.bible_continue_chapter, resume.first.chapter, formatTimeLeft(context, resume.first.video.durationMs - resume.second))
        resume != null -> stringResource(R.string.bible_play_chapter, resume.first.chapter)
        nextBook != null -> stringResource(R.string.bible_next_book, nextBook.video.title)
        else -> stringResource(R.string.bible_play_chapter, 1)
    }
    val allDownloaded = book.chapters.all { downloads[it.id] != null }

    val fill = runFill(lens.color)
    val tick = runInk(lens.color)
    val stripe = lens.stripe?.let { runColor(it.color).copy(alpha = 0.6f) }
    Column(Modifier.fillMaxSize()) {
        val looking = !lens.isCurrent
        if (looking) LookBackBar(runs, lens, onBack = { pocket.runView.view = RunView.Current }, Modifier.padding(top = contentPadding.calculateTopPadding()))
        LazyVerticalGrid(
            columns = if (isLargeScreen()) GridCells.Adaptive(76.dp) else GridCells.Fixed(6),
            contentPadding = PaddingValues(
                start = 16.dp, end = 16.dp, top = (if (looking) 0.dp else contentPadding.calculateTopPadding()) + 4.dp,
                bottom = contentPadding.calculateBottomPadding() + 16.dp,
            ),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth().weight(1f),
        ) {
            full {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(R.string.bible_book_progress, heard, book.chapters.size) + " · " + formatDuration(book.durationMs / 1000.0),
                            style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, modifier = Modifier.weight(1f),
                        )
                        // The whole book; single chapters download from their options (hold a chapter).
                        Row(
                            Modifier.clip(RoundedCornerShape(50)).clickable(enabled = !allDownloaded) { confirmDownload = true }.padding(horizontal = 8.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(if (allDownloaded) Icons.Rounded.CheckCircle else Icons.Rounded.Download, null, tint = if (allDownloaded) Pocket.Success else Pocket.Accent, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(4.dp))
                            Text(stringResource(if (allDownloaded) R.string.common_downloaded else R.string.bible_download_all), style = MaterialTheme.typography.labelLarge,
                                color = if (allDownloaded) Pocket.TextSecondary else Pocket.Accent)
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    Box(Modifier.fillMaxWidth().height(5.dp).clip(RoundedCornerShape(3.dp)).background(Pocket.SurfaceHighest)) {
                        Box(Modifier.fillMaxWidth(heard.toFloat() / book.chapters.size).height(5.dp).background(lens.color))
                    }
                }
            }
            full {
                Row(
                    Modifier.padding(vertical = 8.dp).fillMaxWidth().clip(RoundedCornerShape(50)).background(Pocket.Accent)
                        .clickable { actions.play(target.video, all, false) }.padding(horizontal = 16.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Rounded.PlayArrow, null, tint = Pocket.OnAccent, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(label, color = Pocket.OnAccent, style = MaterialTheme.typography.labelLarge, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            items(book.chapters, key = { it.id }) { chapter ->
                // Plain values: a tile whose marks didn't change isn't redrawn when progress is saved.
                val state = states[chapter.id]
                val download = downloads[chapter.id]
                val isHeard = chapter.key in lens.heard
                ChapterTile(
                    chapter = chapter,
                    heard = isHeard,
                    fill = fill,
                    tick = tick,
                    heardLabel = lens.legend?.let { stringResource(R.string.runs_legend_heard_in, it) } ?: stringResource(R.string.bible_legend_heard),
                    stripe = if (chapter.key in lens.stripeKeys) stripe else null,
                    stripeLabel = lens.stripe?.let { stringResource(R.string.runs_legend_only_in, it.name) },
                    touched = state != null || isHeard,
                    // How far a started chapter got belongs to the current run.
                    resumeFraction = state?.takeIf { lens.isCurrent && !isHeard && it.canResume }?.fraction,
                    downloaded = download?.isDone,
                    current = playback.videoId == chapter.id,
                    playing = playback.isPlaying,
                    onClick = { actions.play(chapter.video, all, false) },
                    onLongClick = { options = chapter },
                )
            }
            full {
                Column(Modifier.padding(top = 12.dp)) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Legend(lens.legend?.let { stringResource(R.string.runs_legend_heard_in, it) } ?: stringResource(R.string.bible_legend_heard)) {
                            Box(Modifier.size(12.dp).clip(RoundedCornerShape(3.dp)).background(runFill(lens.color)))
                        }
                        if (lens.stripe != null && stripe != null) Legend(stringResource(R.string.runs_legend_only_in, lens.stripe.name)) {
                            Box(Modifier.size(12.dp).clip(RoundedCornerShape(3.dp)).background(Pocket.SurfaceHigh)) {
                                Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(3.dp).background(stripe))
                            }
                        }
                        Legend(stringResource(R.string.bible_legend_started)) { Box(Modifier.width(12.dp).height(3.dp).clip(RoundedCornerShape(2.dp)).background(Pocket.Accent)) }
                        Legend(stringResource(R.string.bible_legend_downloaded)) { Icon(Icons.Rounded.Download, null, tint = Pocket.TextMuted, modifier = Modifier.size(12.dp)) }
                        Legend(stringResource(R.string.bible_legend_playing)) { Icon(Icons.Rounded.GraphicEq, null, tint = Pocket.Accent, modifier = Modifier.size(12.dp)) }
                    }
                    Spacer(Modifier.height(6.dp))
                    Text(stringResource(R.string.bible_hold_hint), style = MaterialTheme.typography.bodySmall, color = Pocket.TextMuted)
                }
            }
        }
    }

    options?.let { chapter -> ChapterSheet(chapter, runs, states[chapter.id], downloads[chapter.id], all) { options = null } }

    if (confirmDownload) {
        val missing = book.chapters.filter { downloads[it.id] == null }
        AlertDialog(
            onDismissRequest = { confirmDownload = false },
            title = { Text(stringResource(R.string.bible_download_title, book.name)) },
            text = { Text(stringResource(R.string.bible_download_body, missing.size, formatBytes(missing.sumOf { it.video.files?.firstOrNull()?.filesize ?: 0 }))) },
            confirmButton = {
                TextButton(onClick = {
                    val language = pocket.core.settings.current.bibleLanguageCode
                    missing.forEach { pocket.media.downloads.download(it.video, it.video.audioQuality ?: return@forEach, language) }
                    confirmDownload = false
                }) { Text(stringResource(R.string.common_download), color = Pocket.Accent) }
            },
            dismissButton = { TextButton(onClick = { confirmDownload = false }) { Text(stringResource(R.string.common_cancel)) } },
            containerColor = Pocket.SurfaceHigh,
        )
    }
}

/**
 * One chapter: [heard] (filled with [fill], [tick] ✓), [stripe] (heard only in the last
 * run: a faint line along the bottom), [touched] (played at all: brighter number),
 * [resumeFraction] (started: progress bar), [downloaded] (null = no; false = still downloading).
 * Screen readers get "Chapter 3" and each mark in words (colour is never the only sign).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChapterTile(
    chapter: BibleChapter,
    heard: Boolean,
    fill: Color,
    tick: Color,
    heardLabel: String,
    stripe: Color?,
    stripeLabel: String?,
    touched: Boolean,
    resumeFraction: Float?,
    downloaded: Boolean?,
    current: Boolean,
    playing: Boolean,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
) {
    val name = stringResource(R.string.runs_chapter, chapter.chapter)
    val marks = listOfNotNull(
        heardLabel.takeIf { heard },
        stripeLabel.takeIf { stripe != null },
        stringResource(R.string.bible_legend_started).takeIf { resumeFraction != null },
        stringResource(R.string.bible_legend_downloaded).takeIf { downloaded != null },
        stringResource(R.string.bible_legend_playing).takeIf { current && playing },
    ).joinToString(", ")
    Box(
        Modifier
            .aspectRatio(1f)
            .clip(RoundedCornerShape(10.dp))
            .background(if (heard) fill else Pocket.SurfaceHigh)
            .combinedClickable(
                onClick = onClick, onLongClick = onLongClick,
                onClickLabel = stringResource(R.string.common_play), onLongClickLabel = stringResource(R.string.common_more),
            )
            .clearAndSetSemantics {
                contentDescription = name
                if (marks.isNotEmpty()) stateDescription = marks
            },
        contentAlignment = Alignment.Center,
    ) {
        when {
            current && playing -> Icon(Icons.Rounded.GraphicEq, null, tint = Pocket.Accent, modifier = Modifier.size(20.dp))
            // In the player but paused: its number in the accent colour.
            current -> Text("${chapter.chapter}", fontSize = 15.sp, color = Pocket.Accent, fontWeight = FontWeight.Bold)
            else -> Text("${chapter.chapter}", fontSize = 15.sp, color = if (touched) Pocket.TextPrimary else Pocket.TextSecondary)
        }
        if (heard) Icon(Icons.Rounded.Check, null, tint = tick, modifier = Modifier.align(Alignment.TopEnd).padding(3.dp).size(11.dp))
        if (stripe != null) Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(3.dp).background(stripe))
        if (downloaded != null) Icon(
            Icons.Rounded.Download, null,
            tint = if (downloaded) Pocket.TextMuted else Pocket.Accent,
            modifier = Modifier.align(Alignment.TopStart).padding(3.dp).size(11.dp),
        )
        // How far a started chapter got.
        if (resumeFraction != null) {
            Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = 6.dp, vertical = 5.dp).height(3.dp).clip(RoundedCornerShape(2.dp)).background(Pocket.SurfaceHighest)) {
                Box(Modifier.fillMaxWidth(resumeFraction.coerceAtLeast(0.05f)).height(3.dp).background(Pocket.Accent))
            }
        }
    }
}

/**
 * Held chapter: when and in which language it was heard in each run, continue or start
 * over, mark heard in the current run (or not heard, with Undo), download or remove.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ChapterSheet(chapter: BibleChapter, runs: RunsState, state: WatchState?, download: DownloadItem?, all: List<app.jwpocket.core.model.Video>, onDismiss: () -> Unit) {
    val pocket = LocalPocket.current
    val actions = LocalVideoActions.current
    val snack = LocalSnackbar.current
    val context = LocalContext.current
    val video = chapter.video
    val current = runs.current
    val heard = chapter.key in runs.currentHeard
    val runName = current?.let { runLabel(it) }
    ModalBottomSheet(onDismissRequest = onDismiss, containerColor = Pocket.Surface) {
        // Scrolls: a run per history row, large fonts or landscape push the actions down.
        Column(Modifier.verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 12.dp)) {
            Text(video.title, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(horizontal = 24.dp))
            Text(
                when {
                    heard && runName != null -> stringResource(R.string.runs_heard_in, runName)
                    state?.canResume == true -> stringResource(R.string.bible_status_started, formatClock(state.positionMs), formatClock(state.durationMs))
                    runName != null -> stringResource(R.string.runs_not_heard_in, runName)
                    else -> stringResource(R.string.bible_status_new)
                },
                style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary,
                modifier = Modifier.padding(horizontal = 24.dp, vertical = 4.dp),
            )
            ChapterHistory(runs, chapter.key)
            Spacer(Modifier.height(8.dp))
            if (state?.canResume == true) {
                SheetAction(Icons.Rounded.PlayArrow, stringResource(R.string.bible_continue_from, formatClock(state.positionMs))) { actions.play(video, all, false); onDismiss() }
                SheetAction(Icons.Rounded.Replay, stringResource(R.string.bible_play_start)) { actions.play(video, all, true); onDismiss() }
            } else {
                SheetAction(Icons.Rounded.PlayArrow, stringResource(R.string.common_play)) { actions.play(video, all, true); onDismiss() }
            }
            if (heard) SheetAction(Icons.Rounded.RemoveDone, current?.let { stringResource(R.string.runs_mark_not_heard_in, it.name) } ?: stringResource(R.string.bible_mark_not_heard)) {
                val removed = pocket.core.progress.markNotHeard(chapter.book, chapter.chapter)
                onDismiss()
                val message = context.getString(R.string.runs_unmarked, video.title, current?.name.orEmpty())
                snack.later {
                    val undo = removed.await()
                    snack.show(message, context.getString(R.string.runs_undo)) { snack.later { pocket.core.progress.restore(undo).await() } }
                }
            } else SheetAction(Icons.Rounded.Check, current?.let { stringResource(R.string.runs_mark_heard_in, it.name) } ?: stringResource(R.string.bible_mark_heard)) {
                pocket.core.progress.markFinished(video)
                onDismiss()
                snack.show(context.getString(R.string.runs_marked_by_hand, video.title))
            }
            when {
                download == null -> SheetAction(Icons.Rounded.Download, stringResource(R.string.bible_download_chapter, formatBytes(video.files?.firstOrNull()?.filesize ?: 0))) {
                    video.audioQuality?.let { pocket.media.downloads.download(video, it, pocket.core.settings.current.bibleLanguageCode) }
                    onDismiss()
                }
                download.isDone -> SheetAction(Icons.Rounded.Delete, stringResource(R.string.bible_remove_download)) { pocket.media.downloads.remove(video.id); onDismiss() }
                else -> SheetAction(Icons.Rounded.Close, stringResource(R.string.common_cancel_download)) { pocket.media.downloads.remove(video.id); onDismiss() }
            }
        }
    }
}

@Composable
private fun SheetAction(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 24.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = Pocket.TextSecondary)
        Spacer(Modifier.width(16.dp))
        Text(label, style = MaterialTheme.typography.bodyLarge)
    }
}

@Composable
private fun Legend(label: String, swatch: @Composable () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        swatch()
        Spacer(Modifier.width(5.dp))
        Text(label, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
    }
}

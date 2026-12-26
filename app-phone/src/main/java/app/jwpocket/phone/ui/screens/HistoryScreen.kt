package app.jwpocket.phone.ui.screens

import android.text.format.DateFormat
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Headphones
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.media3.common.util.UnstableApi
import app.jwpocket.core.data.ChapterRef
import app.jwpocket.core.data.HistoryDay
import app.jwpocket.core.data.HistoryEntry
import app.jwpocket.core.data.LibraryRepository
import app.jwpocket.core.data.RunColors
import app.jwpocket.core.util.formatClock
import app.jwpocket.core.util.formatTimeLeft
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.LocalPocket
import app.jwpocket.phone.ui.LocalVideoActions
import app.jwpocket.phone.ui.components.EmptyState
import app.jwpocket.phone.ui.theme.Pocket
import coil.compose.AsyncImage
import java.util.Calendar
import java.util.Date
import java.util.GregorianCalendar
import java.util.TimeZone

/** History's filters: everything, or one kind. */
private enum class HistoryFilter(val kinds: Set<DownloadKind>) {
    All(DownloadKind.entries.toSet()),
    Bible(setOf(DownloadKind.Bible)),
    Videos(setOf(DownloadKind.Videos)),
    Audio(setOf(DownloadKind.Music, DownloadKind.Dramas)),
}

/**
 * Everything played (Bible chapters, videos, audio), newest first, by day. Kept until
 * cleared. A tap goes back to where it stopped: a Bible chapter plays on in its book,
 * a video or song opens in the player at that point.
 * [bibleOnly]: opened from the Bible tab, only Bible chapters (no filters; clearing takes out only them).
 */
@OptIn(UnstableApi::class)
@Composable
fun HistoryScreen(contentPadding: PaddingValues, bibleOnly: Boolean, onBack: () -> Unit, onOpenBible: () -> Unit, onOpenBook: (Int) -> Unit) {
    val pocket = LocalPocket.current
    val actions = LocalVideoActions.current
    val loaded by pocket.core.history.entries.collectAsState()
    val entries = remember(loaded, bibleOnly) { loaded.orEmpty().let { all -> if (bibleOnly) all.filter { DownloadKind.of(it.video) == DownloadKind.Bible } else all } }
    val runs by pocket.core.runs.state.collectAsState()
    var filter by rememberSaveable { mutableStateOf(if (bibleOnly) HistoryFilter.Bible else HistoryFilter.All) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var confirmClear by remember { mutableStateOf(false) }
    val q = LibraryRepository.normalize(query)
    val shown = remember(entries, filter, q) {
        entries.filter { DownloadKind.of(it.video) in filter.kinds && (q.isEmpty() || LibraryRepository.normalize(it.video.title).contains(q)) }
    }
    val days = remember(shown) { shown.groupBy { it.day }.toList() }
    val bibleTint = runColor(runs.current?.color ?: RunColors.FIRST)

    // Back where it stopped that day (from the start when it was played to the end).
    val open: (HistoryEntry) -> Unit = remember(pocket, actions, onOpenBook) {
        { entry ->
            val video = entry.video
            val startAt = if (entry.state.finished) 0L else entry.state.positionMs
            val chapter = ChapterRef.of(video)
            if (chapter != null) {
                // On in the Bible: the chapter plays (the mini player shows it) in its book, when the
                // Bible tab is in that language (otherwise its book there would show another chapter).
                pocket.media.player.playChapter(video, startAt)
                if (chapter.language == pocket.core.settings.current.bibleLanguageCode) onOpenBook(chapter.book)
            } else actions.playFrom(video, startAt)
        }
    }
    BackHandler(enabled = searching) { searching = false; query = "" }

    Column(Modifier.fillMaxSize()) {
        HistoryTopBar(
            subtitle = if (bibleOnly) stringResource(R.string.history_bible_subtitle) else null,
            clearLabel = stringResource(if (bibleOnly) R.string.history_clear_bible else R.string.library_clear_history),
            searching = searching, query = query, onQuery = { query = it },
            onSearch = { searching = true }, onCloseSearch = { searching = false; query = "" },
            canClear = entries.isNotEmpty(), onClear = { confirmClear = true }, onBack = onBack,
        )
        if (loaded == null) return@Column
        if (entries.isEmpty()) {
            if (bibleOnly) EmptyState(Icons.Rounded.History, stringResource(R.string.history_bible_empty_title), stringResource(R.string.history_bible_empty_body), Modifier.padding(top = 64.dp))
            else EmptyState(Icons.Rounded.History, stringResource(R.string.history_empty_title), stringResource(R.string.history_empty_body), Modifier.padding(top = 64.dp)) {
                TextButton(onClick = onOpenBible) { Text(stringResource(R.string.library_bible_open), color = Pocket.Accent) }
            }
            return@Column
        }
        // From the Bible tab there is only the Bible: no filters.
        if (!bibleOnly) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HistoryFilter.entries.forEach { f ->
                val selected = filter == f
                FilterChip(
                    selected = selected,
                    onClick = { filter = f },
                    label = { Text(stringResource(filterLabel(f))) },
                    leadingIcon = if (selected) ({ Icon(Icons.Rounded.Check, null, modifier = Modifier.size(16.dp)) }) else null,
                    colors = FilterChipDefaults.filterChipColors(
                        selectedContainerColor = Pocket.AccentSoft, selectedLabelColor = Pocket.TextPrimary, selectedLeadingIconColor = Pocket.TextPrimary,
                        labelColor = Pocket.TextSecondary,
                    ),
                )
            }
        }
        LazyColumn(Modifier.fillMaxWidth().weight(1f), contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + 16.dp)) {
            if (shown.isEmpty()) item {
                Text(
                    stringResource(R.string.history_nothing_found), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 24.dp),
                )
            }
            val today = HistoryDay.of(System.currentTimeMillis(), TimeZone.getDefault())
            val yesterday = GregorianCalendar().apply { add(Calendar.DAY_OF_MONTH, -1) }.let { HistoryDay.of(it.timeInMillis, TimeZone.getDefault()) }
            days.forEach { (day, list) ->
                item(key = "day-$day") { DayHeader(day, today, yesterday) }
                items(list, key = { "${it.day}-${it.video.id}" }) { entry ->
                    HistoryRow(entry, bibleTint, showKind = !bibleOnly, onClick = { open(entry) }, onRemove = { pocket.core.history.remove(entry) })
                }
            }
        }
    }

    if (confirmClear) {
        AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text(stringResource(if (bibleOnly) R.string.history_clear_bible_title else R.string.library_clear_history_title)) },
            text = { Text(stringResource(if (bibleOnly) R.string.history_clear_bible_message else R.string.history_clear_message)) },
            confirmButton = {
                TextButton(onClick = {
                    if (bibleOnly) pocket.core.history.clearBible() else pocket.core.history.clear()
                    confirmClear = false
                }) { Text(stringResource(R.string.library_clear_history_confirm), color = Pocket.Accent) }
            },
            dismissButton = { TextButton(onClick = { confirmClear = false }) { Text(stringResource(R.string.common_cancel)) } },
            containerColor = Pocket.SurfaceHigh,
        )
    }
}

private fun filterLabel(filter: HistoryFilter): Int = when (filter) {
    HistoryFilter.All -> R.string.history_filter_all
    HistoryFilter.Bible -> R.string.nav_bible
    HistoryFilter.Videos -> R.string.browse_videos
    HistoryFilter.Audio -> R.string.browse_audio
}

@Composable
private fun HistoryTopBar(
    subtitle: String?,
    clearLabel: String,
    searching: Boolean,
    query: String,
    onQuery: (String) -> Unit,
    onSearch: () -> Unit,
    onCloseSearch: () -> Unit,
    canClear: Boolean,
    onClear: () -> Unit,
    onBack: () -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().statusBarsPadding().heightIn(min = 64.dp).padding(start = 4.dp, end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = if (searching) onCloseSearch else onBack) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.nav_back))
        }
        if (searching) {
            val focus = remember { FocusRequester() }
            LaunchedEffect(Unit) { focus.requestFocus() }
            TextField(
                value = query, onValueChange = onQuery, singleLine = true,
                placeholder = { Text(stringResource(R.string.history_search)) },
                trailingIcon = if (query.isNotEmpty()) ({ IconButton(onClick = { onQuery("") }) { Icon(Icons.Rounded.Close, stringResource(R.string.common_clear_text)) } }) else null,
                shape = RoundedCornerShape(14.dp),
                colors = TextFieldDefaults.colors(
                    focusedContainerColor = Pocket.SurfaceHigh, unfocusedContainerColor = Pocket.SurfaceHigh,
                    focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                ),
                modifier = Modifier.weight(1f).padding(end = 8.dp).focusRequester(focus),
            )
        } else {
            Column(Modifier.weight(1f).padding(start = 4.dp)) {
                Text(
                    stringResource(R.string.library_history), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold,
                    maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.semantics { heading() },
                )
                if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            IconButton(onClick = onSearch) { Icon(Icons.Rounded.Search, stringResource(R.string.history_search)) }
            Box {
                IconButton(onClick = { menu = true }) { Icon(Icons.Rounded.MoreVert, stringResource(R.string.common_more)) }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = Pocket.SurfaceHigh) {
                    DropdownMenuItem(
                        text = { Text(clearLabel) },
                        enabled = canClear,
                        onClick = { menu = false; onClear() },
                    )
                }
            }
        }
    }
}

/** "Today", "Yesterday · Wed 23 Dec", "Mon 21 Dec", "Fri 12 Dec 2025". */
@Composable
private fun DayHeader(day: Int, today: Int, yesterday: Int) {
    val sameYear = rememberDateFormat("EEEdMMM")
    val otherYear = rememberDateFormat("EEEdMMMyyyy")
    val date = remember(day) {
        GregorianCalendar().apply { clear(); set(day / 10_000, day / 100 % 100 - 1, day % 100, 12, 0) }.time
    }
    val label = when (day) {
        today -> stringResource(R.string.history_today)
        yesterday -> stringResource(R.string.history_yesterday) + " · " + sameYear.format(date)
        else -> (if (day / 10_000 == today / 10_000) sameYear else otherYear).format(date)
    }
    Text(
        label.uppercase(), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = Pocket.TextMuted,
        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 6.dp).semantics { heading() },
    )
}

/** One thing played: what it is, how far it got that day, and when. Hold it to take that day's entry out of History. */
@kotlin.OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HistoryRow(entry: HistoryEntry, bibleTint: Color, showKind: Boolean, onClick: () -> Unit, onRemove: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val pocket = LocalPocket.current
    val context = LocalContext.current
    val state = entry.state
    val video = entry.video
    val kind = DownloadKind.of(video)
    val time = remember(state.updatedAt) { DateFormat.getTimeFormat(context).format(Date(state.updatedAt)) }
    // Its verses, once that language's Bible is loaded (until then the row shows the time).
    val bibleChapter by produceState(if (kind == DownloadKind.Bible) pocket.core.bible.chapter(video.id) else null, video.id) {
        if (kind == DownloadKind.Bible && value == null) value = pocket.core.bible.chapterOf(video)
    }
    val where = when {
        state.finished -> stringResource(if (kind == DownloadKind.Bible) R.string.history_heard_end else R.string.history_played_end)
        kind == DownloadKind.Bible -> bibleChapter?.let { chapter ->
            stringResource(R.string.history_stopped_verse, chapter.verseAt(state.positionMs), formatTimeLeft(context, state.remainingMs))
        } ?: stringResource(R.string.history_stopped_at, formatClock(state.positionMs), formatClock(state.durationMs))
        else -> stringResource(R.string.history_stopped_at, formatClock(state.positionMs), formatClock(state.durationMs))
    }
    val kindLabel = stringResource(
        when (kind) {
            DownloadKind.Bible -> R.string.nav_bible
            DownloadKind.Videos -> R.string.history_kind_video
            DownloadKind.Music -> R.string.audio_music
            DownloadKind.Dramas -> R.string.history_kind_drama
        }
    )
    Box {
        Row(
            Modifier.fillMaxWidth()
                .combinedClickable(
                    onClick = onClick, onLongClick = { menu = true },
                    onClickLabel = stringResource(R.string.common_play), onLongClickLabel = stringResource(R.string.details_remove_history),
                )
                .padding(horizontal = 16.dp, vertical = 8.dp).semantics(mergeDescendants = true) {},
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(
                Modifier.size(width = 64.dp, height = 40.dp).clip(RoundedCornerShape(8.dp))
                    .background(if (kind == DownloadKind.Bible) bibleTint.copy(alpha = 0.16f) else Pocket.SurfaceHigh),
                contentAlignment = Alignment.Center,
            ) {
                when {
                    kind == DownloadKind.Bible -> Icon(Icons.AutoMirrored.Rounded.MenuBook, null, tint = runInk(bibleTint), modifier = Modifier.size(20.dp))
                    video.thumbnailUrl != null -> AsyncImage(video.thumbnailUrl, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                    else -> Icon(if (kind == DownloadKind.Dramas) Icons.Rounded.Headphones else Icons.Rounded.MusicNote, null, tint = Pocket.TextSecondary, modifier = Modifier.size(20.dp))
                }
                if (!state.finished && state.fraction > 0f) {
                    Box(Modifier.align(Alignment.BottomStart).fillMaxWidth(state.fraction.coerceAtLeast(0.05f)).height(3.dp).background(Pocket.Accent))
                }
            }
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(video.title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    // Only Bible chapters in the Bible tab's History: no need to say so on every row.
                    if (showKind) "$kindLabel · $where" else where, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    color = if (state.finished) Pocket.Success else Pocket.TextSecondary,
                )
            }
            Spacer(Modifier.width(8.dp))
            Text(time, style = MaterialTheme.typography.bodySmall, color = Pocket.TextMuted)
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }, containerColor = Pocket.SurfaceHigh, offset = DpOffset(16.dp, 0.dp)) {
            DropdownMenuItem(
                text = { Text(stringResource(R.string.details_remove_history)) },
                leadingIcon = { Icon(Icons.Rounded.Delete, null) },
                onClick = { menu = false; onRemove() },
            )
        }
    }
}

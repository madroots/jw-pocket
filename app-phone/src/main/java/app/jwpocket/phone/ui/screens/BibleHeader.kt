package app.jwpocket.phone.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Flag
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Translate
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.jwpocket.core.data.LibraryRepository
import app.jwpocket.core.model.Language
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.LocalPocket
import app.jwpocket.phone.ui.LocalSnackbar
import app.jwpocket.phone.ui.TourStep
import app.jwpocket.phone.ui.theme.Pocket

/**
 * The right side of every Bible screen's top bar: the Bible language chip ("SK") right
 * next to ⋮, whose menu has Reading cycles (past cycles and years) and History.
 */
@Composable
internal fun BibleActions(onOpenRuns: () -> Unit, onOpenHistory: () -> Unit) {
    var languages by rememberSaveable { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        LanguageChip { languages = true }
        BibleMenu(onOpenRuns, onOpenHistory)
    }
    if (languages) BibleLanguageSheet { languages = false }
}

/** The short code of a language ("SK", "EN", "PT-PT"); its JW code when the language list isn't loaded yet. */
private fun shortCode(language: Language?, code: String): String =
    (language?.locale?.takeIf { it.isNotBlank() } ?: code).uppercase().take(5)

@Composable
private fun LanguageChip(onClick: () -> Unit) {
    val pocket = LocalPocket.current
    val settings by pocket.core.settings.settings.collectAsState()
    val languages by pocket.core.languages.languages.collectAsState()
    val code = settings.bibleLanguageCode
    val language = remember(languages, code) { languages.firstOrNull { it.code == code } }
    // The list didn't load at start (offline): try again, so the chip shows "SK", not the JW code.
    LaunchedEffect(languages.isEmpty()) { if (languages.isEmpty()) pocket.core.languages.load(settings.languageCode) }
    val description = stringResource(R.string.bible_language_chip, language?.vernacular ?: pocket.core.languages.name(code))
    // 48 dp to touch, a compact pill to see.
    Box(
        Modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(50)).clickable(role = Role.Button, onClick = onClick)
            .clearAndSetSemantics { contentDescription = description; role = Role.Button },
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.clip(RoundedCornerShape(16.dp)).background(Pocket.SurfaceHigh).heightIn(min = 32.dp).padding(start = 9.dp, end = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Rounded.Translate, null, tint = Pocket.TextSecondary, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(5.dp))
            Text(shortCode(language, code), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold, maxLines = 1)
        }
    }
}

/**
 * ⋮: Reading cycles first (with the cycle shown now: its colour and name), then History. The guided tour
 * (What's new › Show me) lights the button and the entry, and holds the menu open on its second step.
 */
@Composable
private fun BibleMenu(onOpenRuns: () -> Unit, onOpenHistory: () -> Unit) {
    val pocket = LocalPocket.current
    val tour = pocket.tour
    val runs by pocket.core.runs.state.collectAsState()
    val lens = rememberGridLens(runs, pocket.runView.view)
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(onClick = { open = true }, modifier = Modifier.onGloballyPositioned { tour.menuButton = it }) {
            Icon(Icons.Rounded.MoreVert, stringResource(R.string.common_more))
        }
        DropdownMenu(
            expanded = open || tour.step == TourStep.Entry,
            // On the tour's step the tour's own window takes the taps (and Back skips the tour).
            onDismissRequest = { if (tour.step != TourStep.Entry) open = false },
            containerColor = Pocket.SurfaceHigh,
        ) {
            // Looking back: "Viewing 2025" in its colour takes the line under the title (beside it, long titles wrap).
            val viewing = when {
                lens.run != null -> stringResource(R.string.runs_menu_viewing, lens.run.name)
                lens.year != null -> stringResource(R.string.runs_menu_viewing, "${lens.year}")
                else -> null
            }
            val hint = if (viewing == null) runs.current?.name else null
            MenuEntry(
                Icons.Rounded.Flag, runInk(lens.color), stringResource(R.string.runs_title), viewing ?: stringResource(R.string.runs_menu_detail),
                detailColor = if (viewing != null) runInk(lens.color) else Pocket.TextSecondary,
                hint = hint, dot = lens.color.takeIf { hint != null },
                modifier = Modifier.onGloballyPositioned { tour.menuEntry = it },
            ) { open = false; onOpenRuns() }
            MenuEntry(Icons.Rounded.History, Pocket.TextSecondary, stringResource(R.string.library_history), stringResource(R.string.history_menu_detail)) {
                open = false; onOpenHistory()
            }
        }
    }
}

@Composable
private fun MenuEntry(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    iconTint: Color,
    title: String,
    detail: String,
    detailColor: Color = Pocket.TextSecondary,
    hint: String? = null,
    hintColor: Color = Pocket.TextSecondary,
    dot: Color? = null,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    DropdownMenuItem(
        text = {
            Column {
                Text(title, style = MaterialTheme.typography.bodyLarge)
                Text(detail, style = MaterialTheme.typography.bodySmall, color = detailColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        },
        leadingIcon = { Icon(icon, null, tint = iconTint) },
        trailingIcon = if (hint != null) ({
            Row(Modifier.padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                if (dot != null) {
                    Dot(dot, 9.dp)
                    Spacer(Modifier.width(5.dp))
                }
                Text(hint, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = hintColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }) else null,
        onClick = onClick,
        modifier = modifier.heightIn(min = 56.dp),
    )
}

/**
 * Tap the chip: the Bible's language. The most used languages on top (the same counts as the
 * subtitle and player language lists) with the video language, so switching back and forth is
 * two taps. Only the Bible changes; heard chapters count in every language.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun BibleLanguageSheet(onDismiss: () -> Unit) {
    val pocket = LocalPocket.current
    val snack = LocalSnackbar.current
    val context = LocalContext.current
    val settings by pocket.core.settings.settings.collectAsState()
    val languages by pocket.core.languages.languages.collectAsState()
    var query by rememberSaveable { mutableStateOf("") }
    // Sign languages have no Bible audio.
    val all = remember(languages) { languages.filterNot { it.isSignLanguage } }
    val current = settings.bibleLanguageCode
    val mostUsed = remember(all, settings.languageUses, settings.languageCode, current) {
        // The video language never counts (as in the player), but it's always one tap away.
        fun bible(code: String) = all.firstOrNull { it.code == code }
        (settings.languagesByUse.filter { it != current }.mapNotNull(::bible).take(MOST_USED_SHOWN) + listOfNotNull(bible(settings.languageCode)))
            .distinct().filter { it.code != current }
    }
    val q = LibraryRepository.normalize(query)
    val found = remember(all, q) {
        if (q.isEmpty()) all else all.filter { LibraryRepository.normalize(it.vernacular).contains(q) || LibraryRepository.normalize(it.name).contains(q) }
    }
    val pick = { language: Language ->
        val before = pocket.core.settings.current
        onDismiss()
        // Picking the language already followed (the video language) keeps it from now on, even when the videos change.
        if (language.code != before.bibleLanguage) pocket.core.settings.setBibleLanguage(language.code)
        if (language.code != before.bibleLanguageCode) {
            snack.show(context.getString(R.string.bible_language_changed, language.vernacular), context.getString(R.string.runs_undo)) {
                pocket.core.settings.update { it.copy(bibleLanguage = before.bibleLanguage, languageUses = before.languageUses) }
            }
        }
    }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Pocket.Surface) {
        LazyColumn(Modifier.navigationBarsPadding().selectableGroup()) {
            item {
                Text(
                    stringResource(R.string.bible_language_title), style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.padding(horizontal = 24.dp).semantics { heading() },
                )
                Text(
                    stringResource(R.string.bible_language_note), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary,
                    modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 4.dp),
                )
                TextField(
                    value = query, onValueChange = { query = it }, singleLine = true,
                    placeholder = { Text(stringResource(R.string.search_languages)) },
                    leadingIcon = { Icon(Icons.Rounded.Search, null) },
                    shape = RoundedCornerShape(14.dp),
                    colors = TextFieldDefaults.colors(
                        focusedContainerColor = Pocket.SurfaceHigh, unfocusedContainerColor = Pocket.SurfaceHigh,
                        focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent,
                    ),
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp),
                )
            }
            if (q.isEmpty()) {
                all.firstOrNull { it.code == current }?.let { language -> item(key = "current") { LanguageRow(language, selected = true) { pick(language) } } }
                if (mostUsed.isNotEmpty()) {
                    item { ListLabel(stringResource(R.string.language_most_used)) }
                    items(mostUsed, key = { "used-" + it.code }) { language -> LanguageRow(language, selected = false) { pick(language) } }
                }
                item { ListLabel(stringResource(R.string.language_all)) }
            }
            // Without a search the current language is already at the top.
            items(if (q.isEmpty()) found.filter { it.code != current } else found, key = { it.code }) { language ->
                LanguageRow(language, selected = language.code == current) { pick(language) }
            }
        }
    }
}

/** The most used languages listed on top of the Bible language sheet (besides the one read now and the video language). */
private const val MOST_USED_SHOWN = 3

@Composable
private fun ListLabel(text: String) {
    Text(
        text.uppercase(locale()), style = MaterialTheme.typography.labelSmall, color = Pocket.TextMuted,
        modifier = Modifier.padding(start = 24.dp, end = 24.dp, top = 14.dp, bottom = 4.dp).semantics { heading() },
    )
}

@Composable
private fun LanguageRow(language: Language, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .heightIn(min = 52.dp).padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            val locale = locale()
            Text(language.vernacular.replaceFirstChar { it.titlecase(locale) }, style = MaterialTheme.typography.bodyLarge, color = if (selected) Pocket.Accent else Pocket.TextPrimary)
            val detail = listOfNotNull(language.name.takeIf { it != language.vernacular }, language.locale?.uppercase()).joinToString(" · ")
            if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, color = Pocket.TextMuted)
        }
        if (selected) Icon(Icons.Rounded.Check, null, tint = Pocket.Accent)
    }
}

/** A Bible screen's [title] row: back (book screens), the title, and the chip with ⋮. */
@Composable
internal fun BibleTitleRow(
    title: String,
    subtitle: String?,
    onBack: (() -> Unit)?,
    onOpenRuns: () -> Unit,
    onOpenHistory: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(modifier.fillMaxWidth().padding(start = if (onBack != null) 4.dp else 0.dp), verticalAlignment = Alignment.CenterVertically) {
        if (onBack != null) IconButton(onClick = onBack) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, stringResource(R.string.nav_back))
        }
        Column(Modifier.weight(1f).padding(start = if (onBack != null) 2.dp else 0.dp)) {
            Text(
                title, style = if (onBack != null) MaterialTheme.typography.titleLarge else MaterialTheme.typography.headlineMedium,
                fontWeight = if (onBack != null) FontWeight.Bold else null, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = if (title.isNotEmpty()) Modifier.semantics { heading() } else Modifier,
            )
            if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
        }
        BibleActions(onOpenRuns, onOpenHistory)
    }
}

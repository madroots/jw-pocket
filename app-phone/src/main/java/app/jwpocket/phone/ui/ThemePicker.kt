package app.jwpocket.phone.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.jwpocket.phone.R
import app.jwpocket.phone.ui.theme.Pocket
import app.jwpocket.phone.ui.theme.PocketPalette

/**
 * Asked once (first start, or the first start after the update that brought
 * themes): pick a colour theme. Each tap shows it on the whole app at once;
 * Continue (or Back) keeps the one shown. Settings › Theme changes it later.
 */
@Composable
fun ThemePickerDialog(onPicked: (PocketPalette) -> Unit) {
    var shown by remember { mutableStateOf(Pocket.palette) }
    fun preview(p: PocketPalette) { shown = p; Pocket.palette = p }
    Dialog(onDismissRequest = { onPicked(shown) }, properties = DialogProperties(dismissOnClickOutside = false, usePlatformDefaultWidth = false)) {
        BackHandler { onPicked(shown) }
        Column(
            Modifier.padding(20.dp).fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Pocket.SurfaceHigh)
                .verticalScroll(rememberScrollState()).padding(20.dp),
        ) {
            Text(stringResource(R.string.theme_pick_title), style = MaterialTheme.typography.headlineSmall, color = Pocket.TextPrimary)
            Spacer(Modifier.height(4.dp))
            Text(stringResource(R.string.theme_pick_body), style = MaterialTheme.typography.bodyMedium, color = Pocket.TextSecondary)
            Spacer(Modifier.height(16.dp))
            PocketPalette.entries.chunked(2).forEach { pair ->
                Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    pair.forEach { p ->
                        ThemeCard(p, selected = p == shown, modifier = Modifier.weight(1f)) { preview(p) }
                    }
                    // An odd last card keeps half the width, like the others.
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
            Spacer(Modifier.height(4.dp))
            Button(
                onClick = { onPicked(shown) },
                modifier = Modifier.fillMaxWidth().height(48.dp),
                colors = ButtonDefaults.buttonColors(containerColor = Pocket.Accent, contentColor = Pocket.OnAccent),
                shape = RoundedCornerShape(12.dp),
            ) { Text(stringResource(R.string.theme_pick_done)) }
        }
    }
}

/** A theme as a little screen in its own colours: a title, two rows and its accent. */
@Composable
private fun ThemeCard(palette: PocketPalette, selected: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier
            .clip(RoundedCornerShape(16.dp))
            .border(if (selected) 2.dp else 1.dp, if (selected) Pocket.Accent else Pocket.SurfaceHighest, RoundedCornerShape(16.dp))
            .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
            .padding(6.dp)
    ) {
        Box(Modifier.fillMaxWidth().height(86.dp).clip(RoundedCornerShape(11.dp)).background(palette.background).padding(10.dp)) {
            Column {
                Box(Modifier.width(44.dp).height(8.dp).clip(CircleShape).background(palette.textPrimary))
                Spacer(Modifier.height(8.dp))
                Box(Modifier.fillMaxWidth().height(14.dp).clip(RoundedCornerShape(4.dp)).background(palette.surfaceHigh))
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f).height(14.dp).clip(RoundedCornerShape(4.dp)).background(palette.surfaceHighest))
                    Spacer(Modifier.width(8.dp))
                    Box(Modifier.size(16.dp).clip(CircleShape).background(palette.accent))
                }
            }
        }
        Row(Modifier.padding(start = 4.dp, top = 8.dp, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(palette.label), style = MaterialTheme.typography.titleSmall, color = Pocket.TextPrimary)
                Text(stringResource(if (palette.light) R.string.theme_kind_light else R.string.theme_kind_dark), style = MaterialTheme.typography.bodySmall, color = Pocket.TextSecondary)
            }
            if (selected) Icon(Icons.Rounded.CheckCircle, null, tint = Pocket.Accent, modifier = Modifier.size(20.dp))
        }
    }
}

/** A small round sample of a theme (background with its accent), for lists. */
@Composable
fun ThemeSwatch(palette: PocketPalette, modifier: Modifier = Modifier) {
    Box(modifier.size(28.dp).clip(CircleShape).background(palette.background).border(1.dp, Pocket.SurfaceHighest, CircleShape), contentAlignment = Alignment.Center) {
        Box(Modifier.size(12.dp).clip(CircleShape).background(palette.accent))
    }
}

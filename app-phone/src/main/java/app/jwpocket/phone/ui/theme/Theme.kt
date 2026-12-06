package app.jwpocket.phone.ui.theme

import androidx.annotation.StringRes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import app.jwpocket.phone.R

/** One colour theme of the app, picked in Settings (or when the app first starts). */
enum class PocketPalette(
    /** Saved in Settings.theme. */
    val key: String,
    @StringRes val label: Int,
    val light: Boolean,
    val background: Color,
    val surface: Color,
    val surfaceHigh: Color,
    val surfaceHighest: Color,
    val accent: Color,
    /** Text and icons on [accent]. */
    val onAccent: Color,
    val success: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textMuted: Color,
    val outline: Color,
    val outlineVariant: Color,
    val error: Color,
    /** Tab bar icons and labels that are not selected. */
    val tabIdle: Color = textMuted,
    /** The selected tab's icon and label. */
    val tabActive: Color = accent,
) {
    /** Near-black with the red accent: the original look. */
    Charcoal(
        "charcoal", R.string.theme_charcoal, light = false,
        background = Color(0xFF0B0C10), surface = Color(0xFF15171D), surfaceHigh = Color(0xFF1E2129), surfaceHighest = Color(0xFF282C36),
        accent = Color(0xFFFF3D5A), onAccent = Color.White, success = Color(0xFF3DDC97),
        textPrimary = Color(0xFFF4F5F7), textSecondary = Color(0xFFA3A8B4), textMuted = Color(0xFF6E7380),
        outline = Color(0xFF3A3F4B), outlineVariant = Color(0xFF262A33), error = Color(0xFFFF6B6B),
    ),

    /** Deep navy with brass, like suit buttons. */
    Navy(
        "navy", R.string.theme_navy, light = false,
        background = Color(0xFF0A1020), surface = Color(0xFF111A2E), surfaceHigh = Color(0xFF18233B), surfaceHighest = Color(0xFF223150),
        accent = Color(0xFFE0AE4C), onAccent = Color(0xFF1B1406), success = Color(0xFF5BD6A2),
        textPrimary = Color(0xFFF1F4FA), textSecondary = Color(0xFFA6B0C4), textMuted = Color(0xFF6B7894),
        outline = Color(0xFF34436A), outlineVariant = Color(0xFF1E2A45), error = Color(0xFFFF7A7A),
    ),

    /** Warm dark brown with copper. */
    Tweed(
        "tweed", R.string.theme_tweed, light = false,
        background = Color(0xFF13110E), surface = Color(0xFF1C1915), surfaceHigh = Color(0xFF26221C), surfaceHighest = Color(0xFF312B23),
        accent = Color(0xFFE5824A), onAccent = Color(0xFF1D0F06), success = Color(0xFF7FCB8A),
        textPrimary = Color(0xFFF6F0E7), textSecondary = Color(0xFFB7AC9C), textMuted = Color(0xFF7E7465),
        outline = Color(0xFF4A4134), outlineVariant = Color(0xFF2E2820), error = Color(0xFFFF7B6B),
    ),

    /** Night navy with the website's blue, like an Oxford shirt. */
    Oxford(
        "oxford", R.string.theme_oxford, light = false,
        background = Color(0xFF0B1426), surface = Color(0xFF0E1A31), surfaceHigh = Color(0xFF12213E), surfaceHighest = Color(0xFF1A2E54),
        accent = Color(0xFF5A82C4), onAccent = Color.White, success = Color(0xFF5BD6A2),
        textPrimary = Color(0xFFE9EFFB), textSecondary = Color(0xFF9CADCB), textMuted = Color(0xFF6F82A5),
        outline = Color(0xFF2C4170), outlineVariant = Color(0xFF172848), error = Color(0xFFFF7A7A),
        tabIdle = Color(0xFF9DAECD), tabActive = Color.White,
    ),

    /** Light: cream and stone with a navy accent. */
    Linen(
        "linen", R.string.theme_linen, light = true,
        background = Color(0xFFF5F2EC), surface = Color(0xFFECE7DE), surfaceHigh = Color(0xFFE4DED2), surfaceHighest = Color(0xFFD8D0C1),
        accent = Color(0xFF24457E), onAccent = Color.White, success = Color(0xFF2E8B57),
        textPrimary = Color(0xFF1B1E25), textSecondary = Color(0xFF565C68), textMuted = Color(0xFF8B909A),
        outline = Color(0xFFB9B1A2), outlineVariant = Color(0xFFD6CFC1), error = Color(0xFFC62828),
    );

    companion object {
        /** The palette saved as [key]; Charcoal when none is picked yet. */
        fun of(key: String?): PocketPalette = entries.firstOrNull { it.key == key } ?: Charcoal
    }
}

/**
 * The colours screens use. They follow the theme picked in Settings: each
 * value reads [palette], so a change redraws whatever uses it.
 */
object Pocket {
    var palette: PocketPalette by mutableStateOf(PocketPalette.Charcoal)

    val Background: Color get() = palette.background
    val Surface: Color get() = palette.surface
    val SurfaceHigh: Color get() = palette.surfaceHigh
    val SurfaceHighest: Color get() = palette.surfaceHighest
    val Accent: Color get() = palette.accent
    val AccentSoft: Color get() = palette.accent.copy(alpha = 0.2f)
    /** Tab bar icons and labels that are not selected. */
    val TabIdle: Color get() = palette.tabIdle
    /** The selected tab's icon and label. */
    val TabActive: Color get() = palette.tabActive
    /** Text and icons on [Accent]. */
    val OnAccent: Color get() = palette.onAccent
    /** The accent over a darkened picture: a light theme's dark accent would vanish there. */
    val AccentOnImage: Color get() = if (palette.light) Color(0xFF9DB8EA) else palette.accent
    val Success: Color get() = palette.success
    val TextPrimary: Color get() = palette.textPrimary
    val TextSecondary: Color get() = palette.textSecondary
    val TextMuted: Color get() = palette.textMuted
    val Scrim = Color(0xCC000000)
}

private fun PocketPalette.colorScheme() = if (light) lightColorScheme(
    primary = accent, onPrimary = onAccent, primaryContainer = accent.copy(alpha = 0.2f), onPrimaryContainer = textPrimary,
    secondary = textSecondary, background = background, onBackground = textPrimary, surface = background, onSurface = textPrimary,
    surfaceVariant = surfaceHigh, onSurfaceVariant = textSecondary, surfaceContainer = surface, surfaceContainerLow = surface,
    surfaceContainerHigh = surfaceHigh, surfaceContainerHighest = surfaceHighest, surfaceContainerLowest = background,
    secondaryContainer = surfaceHighest, onSecondaryContainer = textPrimary, outline = outline, outlineVariant = outlineVariant, error = error,
) else darkColorScheme(
    primary = accent, onPrimary = onAccent, primaryContainer = accent.copy(alpha = 0.2f), onPrimaryContainer = textPrimary,
    secondary = textSecondary, background = background, onBackground = textPrimary, surface = background, onSurface = textPrimary,
    surfaceVariant = surfaceHigh, onSurfaceVariant = textSecondary, surfaceContainer = surface, surfaceContainerLow = surface,
    surfaceContainerHigh = surfaceHigh, surfaceContainerHighest = surfaceHighest, surfaceContainerLowest = background,
    secondaryContainer = surfaceHighest, onSecondaryContainer = textPrimary, outline = outline, outlineVariant = outlineVariant, error = error,
)

private val base = Typography()
private val typography = Typography(
    headlineLarge = base.headlineLarge.copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.5).sp),
    headlineMedium = base.headlineMedium.copy(fontWeight = FontWeight.Bold, letterSpacing = (-0.25).sp),
    headlineSmall = base.headlineSmall.copy(fontWeight = FontWeight.Bold),
    titleLarge = base.titleLarge.copy(fontWeight = FontWeight.Bold),
    titleMedium = base.titleMedium.copy(fontWeight = FontWeight.SemiBold),
    titleSmall = base.titleSmall.copy(fontWeight = FontWeight.SemiBold),
    labelSmall = TextStyle(fontSize = 11.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.3.sp),
)

@Composable
fun PocketTheme(content: @Composable () -> Unit) {
    val palette = Pocket.palette
    val colors = remember(palette) { palette.colorScheme() }
    MaterialTheme(colorScheme = colors, typography = typography, content = content)
}

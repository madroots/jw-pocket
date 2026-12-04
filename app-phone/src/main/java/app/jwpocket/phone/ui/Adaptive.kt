package app.jwpocket.phone.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp

/**
 * Tablets, unfolded foldables and Chromebooks: the shorter side is at least 600 dp
 * (the Android "sw600dp" line, which doesn't change with rotation). Everything the
 * app does differently on a large screen asks this; phones keep the phone layout.
 */
fun Configuration.isLargeScreen(): Boolean = smallestScreenWidthDp >= LARGE_SCREEN_DP

@Composable
fun isLargeScreen(): Boolean = LocalConfiguration.current.isLargeScreen()

/**
 * Lists of settings and languages: on a large screen a centred column of a readable width
 * instead of rows stretched across it. Phones: [content] as it is.
 */
@Composable
fun ReadableWidth(content: @Composable () -> Unit) {
    if (!isLargeScreen()) return content()
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
        Box(Modifier.widthIn(max = READABLE_WIDTH)) { content() }
    }
}

private const val LARGE_SCREEN_DP = 600
private val READABLE_WIDTH = 720.dp

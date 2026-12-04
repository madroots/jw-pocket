package app.jwpocket.phone.ui

import android.content.res.Configuration
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration

/**
 * Tablets, unfolded foldables and Chromebooks: the shorter side is at least 600 dp
 * (the Android "sw600dp" line, which doesn't change with rotation). Everything the
 * app does differently on a large screen asks this; phones keep the phone layout.
 */
fun Configuration.isLargeScreen(): Boolean = smallestScreenWidthDp >= LARGE_SCREEN_DP

@Composable
fun isLargeScreen(): Boolean = LocalConfiguration.current.isLargeScreen()

private const val LARGE_SCREEN_DP = 600

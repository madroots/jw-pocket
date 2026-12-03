package app.jwpocket.tv

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.lifecycleScope
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Surface
import androidx.tv.material3.SurfaceDefaults
import app.jwpocket.brand.PocketSplash
import app.jwpocket.core.util.withAppLanguage
import app.jwpocket.media.PlaybackService
import app.jwpocket.media.pocketGraph
import app.jwpocket.tv.ui.LocalTv
import app.jwpocket.tv.ui.Tv
import app.jwpocket.tv.ui.TvColors
import app.jwpocket.tv.ui.TvPocket
import app.jwpocket.tv.ui.TvRoot
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {

    // The app's own text in the language chosen in Settings (or the device's).
    override fun attachBaseContext(newBase: Context) = super.attachBaseContext(newBase.withAppLanguage())

    private val graph by lazy { pocketGraph }
    private var openPlayer by mutableStateOf(false)
    private var searchByVoice by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        // The update check waits for the launch animation, so its dialog never covers it.
        val splash = PocketSplash.install(this, savedInstanceState) { if (savedInstanceState == null) graph.core.updates.check() }
        super.onCreate(savedInstanceState)
        // Google TV boxes can show system bars; keep the picture full screen.
        WindowCompat.getInsetsController(window, window.decorView).apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        graph.media.player.warmUp()
        // No screensaver while something plays: it would stop the video (leaving the app pauses
        // it), and the TV only counts remote presses, so autoplay ran into it after a while.
        lifecycleScope.launch {
            graph.media.player.state.map { it.playingOrLoading }.distinctUntilChanged().collect { on ->
                if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
        handle(intent)
        val pocket = TvPocket(graph.core, graph.media)
        setContent {
            Box(Modifier.fillMaxSize()) {
                MaterialTheme(colorScheme = TvColors) {
                    Surface(colors = SurfaceDefaults.colors(containerColor = Tv.Background)) {
                        CompositionLocalProvider(LocalTv provides pocket) {
                            TvRoot(
                                openPlayer,
                                onPlayerOpened = { openPlayer = false },
                                searchByVoice = searchByVoice,
                                onSearchByVoiceTaken = { searchByVoice = false },
                            )
                        }
                    }
                }
                splash.Overlay()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        if (intent?.getBooleanExtra(PlaybackService.EXTRA_OPEN_PLAYER, false) == true) openPlayer = true
    }

    /**
     * Back always means back. Left to Compose, a Back press first just moves
     * focus out of the current group (the player controls, the details
     * buttons), so it took several presses before anything happened. The
     * remote's search key opens Search listening, wherever focus is.
     */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val released = event.action == KeyEvent.ACTION_UP && !event.isCanceled
        when (event.keyCode) {
            KeyEvent.KEYCODE_BACK -> if (released) onBackPressedDispatcher.onBackPressed()
            KeyEvent.KEYCODE_SEARCH -> if (released) onSearchRequested()
            else -> return super.dispatchKeyEvent(event)
        }
        return true
    }

    /** The system's own search request (remotes whose search key the framework handles): voice search in the app. */
    override fun onSearchRequested(): Boolean {
        searchByVoice = true
        return true
    }

    /** On a TV, leaving the app (Home button) pauses the video; Resume picks it up. */
    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) graph.media.player.pause()
    }
}

package app.jwpocket.phone.ui

import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import android.util.Log
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import app.jwpocket.core.CoreGraph
import app.jwpocket.core.data.WatchState
import app.jwpocket.core.model.Video
import app.jwpocket.media.MediaGraph
import app.jwpocket.media.download.DownloadItem

/**
 * The shared graph, for screens and their ViewModels; [runView]: what the Bible grids show (current run, a past run or a year);
 * [tour]: the guided tour of reading cycles (What's new › Show me).
 */
@Stable
class Pocket(val core: CoreGraph, val media: MediaGraph, val runView: RunViewHolder = RunViewHolder(), val tour: RunsTour = RunsTour())

val LocalPocket = staticCompositionLocalOf<Pocket> { error("Pocket graph not provided") }

/**
 * Per-video marks shown on every card: progress, download state, favourite.
 * Cards read them through [rememberMarks], so a download ticking only
 * redraws its own card.
 */
@Stable
class VideoMarks(
    val progress: State<Map<String, WatchState>>,
    val downloads: State<Map<String, DownloadItem>>,
    val favorites: State<Set<String>>,
)

val LocalMarks = staticCompositionLocalOf<VideoMarks> { error("Marks not provided") }

data class Marks(val watch: WatchState?, val download: DownloadItem?, val favorite: Boolean)

@Composable
fun rememberMarks(videoId: String): State<Marks> {
    val marks = LocalMarks.current
    return remember(videoId, marks) {
        derivedStateOf {
            Marks(marks.progress.value[videoId], marks.downloads.value[videoId], videoId in marks.favorites.value)
        }
    }
}

/** What tapping a video does, the same on every screen. */
@Stable
class VideoActions(
    /** Opens the details sheet; [row] is the list it came from (for autoplay). */
    val open: (video: Video, row: List<Video>) -> Unit,
    val play: (video: Video, row: List<Video>, fromStart: Boolean) -> Unit,
    /** Plays [Video] on its own from a given point (History: where it stopped that day). */
    val playFrom: (video: Video, startAtMs: Long) -> Unit,
)

val LocalVideoActions = staticCompositionLocalOf<VideoActions> { error("Actions not provided") }

/** What the Bible grids show: the current reading run, a past run (looking back) or a calendar year. */
sealed interface RunView {
    data object Current : RunView
    data class Run(val id: Long) : RunView
    data class Year(val year: Int) : RunView
}

@Stable
class RunViewHolder {
    var view: RunView by mutableStateOf(RunView.Current)
    /** The Reading cycles sheet was asked for from outside the ⋮ menu (the guided tour's last tap): the Bible screen shown opens it. */
    var runsRequested: Boolean by mutableStateOf(false)
}

/** Short messages at the bottom, with an optional action (Undo); they outlive the screen that showed them. */
@Stable
class PocketSnackbar(private val host: SnackbarHostState, private val scope: CoroutineScope) {
    /** Runs [block] in the app root's scope (e.g. awaits a save, then shows a message). A failed save shows nothing. */
    fun later(block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w("PocketSnackbar", "Not saved", e)
            }
        }
    }

    /** [long]: for undoing something bigger (a deleted run), where 4 seconds is short. */
    fun show(message: String, action: String? = null, long: Boolean = false, onAction: () -> Unit = {}) {
        scope.launch {
            host.currentSnackbarData?.dismiss()
            val result = host.showSnackbar(
                message, actionLabel = action, withDismissAction = false,
                duration = if (long) SnackbarDuration.Long else SnackbarDuration.Short,
            )
            if (result == SnackbarResult.ActionPerformed) onAction()
        }
    }
}

val LocalSnackbar = staticCompositionLocalOf<PocketSnackbar> { error("Snackbar not provided") }

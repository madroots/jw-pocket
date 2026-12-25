package app.jwpocket.core.data

import app.jwpocket.core.data.db.HistoryDao
import app.jwpocket.core.data.db.HistoryEntity
import app.jwpocket.core.model.Video
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.Calendar
import java.util.TimeZone

/** A local date as yyyyMMdd (20261225): History's days. */
object HistoryDay {
    fun of(ms: Long, zone: TimeZone): Int {
        val calendar = Calendar.getInstance(zone)
        calendar.timeInMillis = ms
        return calendar.get(Calendar.YEAR) * 10_000 + (calendar.get(Calendar.MONTH) + 1) * 100 + calendar.get(Calendar.DAY_OF_MONTH)
    }
}

/** Something played on [day]: how far it got that day ([state]: position, or played to the end). */
data class HistoryEntry(val day: Int, val state: WatchState) {
    val video: Video get() = state.video
}

/**
 * Everything played (Bible chapters, videos, audio), by day, newest first. Each thing
 * has one entry a day, with where it stopped that day. Entries stay until the person
 * clears History; resume points ([ProgressRepository]) and reading runs are separate
 * and stay when History is cleared.
 */
class HistoryRepository(
    private val dao: HistoryDao,
    private val scope: CoroutineScope,
    private val zone: () -> TimeZone = TimeZone::getDefault,
) {
    val entries: StateFlow<List<HistoryEntry>> = dao.observeAll()
        .map { rows ->
            rows.mapNotNull { row ->
                val video = row.videoJson.toVideo() ?: return@mapNotNull null
                HistoryEntry(row.day, WatchState(video, row.positionMs, row.durationMs, row.finished, row.updatedAt))
            }
        }
        .stateIn(scope, SharingStarted.Eagerly, emptyList())

    /**
     * [video] played to [positionMs] at [at]: today's entry for it now says so. Once played
     * to the end on a day, the day's entry stays "to the end" (hearing the start again
     * that day doesn't undo it).
     */
    fun record(video: Video, positionMs: Long, durationMs: Long, finished: Boolean, at: Long = System.currentTimeMillis()) {
        val day = HistoryDay.of(at, zone())
        val json = video.toJson()
        scope.launch {
            val ended = finished || dao.get(video.id, day)?.finished == true
            dao.upsert(HistoryEntity(video.id, day, json, if (finished) durationMs else positionMs, durationMs, ended, at))
        }
    }

    /** Takes [videoId] out of History, every day. */
    fun remove(videoId: String) {
        scope.launch { dao.deleteVideo(videoId) }
    }

    fun clear() {
        scope.launch { dao.clear() }
    }
}

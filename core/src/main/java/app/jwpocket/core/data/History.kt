package app.jwpocket.core.data

import app.jwpocket.core.data.db.HistoryDao
import app.jwpocket.core.data.db.HistoryEntity
import app.jwpocket.core.model.Video
import android.util.Log
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.Calendar
import java.util.GregorianCalendar
import java.util.TimeZone

/** A local date as yyyyMMdd (20261225): History's days. Always the Gregorian calendar, whatever the phone's locale. */
object HistoryDay {
    fun of(ms: Long, zone: TimeZone): Int {
        val calendar = GregorianCalendar(zone)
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
 * clears History (or removes one thing); resume points ([ProgressRepository]) and
 * reading runs are separate and stay.
 *
 * Writes go through one queue, in the order they were made.
 */
class HistoryRepository(
    private val dao: HistoryDao,
    private val scope: CoroutineScope,
    private val zone: () -> TimeZone = TimeZone::getDefault,
) {
    /** Decoded entries by videoId/day, reused while their row doesn't change (the JSON is decoded once). */
    private var decoded: Map<Pair<String, Int>, Pair<Long, HistoryEntry>> = emptyMap()

    /** Read only while a screen shows it (History, Library's Recently played); null until read. */
    val entries: StateFlow<List<HistoryEntry>?> = dao.observeAll()
        .map { rows ->
            val before = decoded
            val now = HashMap<Pair<String, Int>, Pair<Long, HistoryEntry>>(rows.size)
            val list = rows.mapNotNull { row ->
                val key = row.videoId to row.day
                val entry = before[key]?.takeIf { it.first == row.updatedAt && it.second.state.positionMs == row.positionMs }?.second
                    ?: HistoryEntry(row.day, WatchState(row.videoJson.toVideo() ?: return@mapNotNull null, row.positionMs, row.durationMs, row.finished, row.updatedAt))
                now[key] = row.updatedAt to entry
                entry
            }
            decoded = now
            list
        }
        .stateIn(scope, SharingStarted.WhileSubscribed(5_000), null)

    private val writes = Channel<suspend () -> Unit>(Channel.UNLIMITED)

    init {
        scope.launch {
            for (write in writes) {
                // One failed write (a full disk) must not stop the ones after it.
                try {
                    write()
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w("HistoryRepository", "Not saved", e)
                }
            }
        }
    }

    /**
     * [video] played to [positionMs] at [at]: today's entry for it now says so. Once played
     * to the end on a day, the day's entry stays "to the end" (hearing the start again
     * that day doesn't undo it).
     */
    fun record(video: Video, positionMs: Long, durationMs: Long, finished: Boolean, at: Long = System.currentTimeMillis()) {
        val day = HistoryDay.of(at, zone())
        val json = video.toJson()
        writes.trySend {
            val ended = finished || dao.get(video.id, day)?.finished == true
            dao.upsert(HistoryEntity(video.id, day, json, if (finished) durationMs else positionMs, durationMs, ended, at))
        }
    }

    /** Videos and audio played, each once, newest first (no Bible chapters): Library's Recently played. */
    fun recentVideos(limit: Int): Flow<List<Video>> =
        dao.observeRecentVideos(limit).map { rows -> rows.mapNotNull { it.videoJson.toVideo() }.distinctBy { it.id } }.flowOn(Dispatchers.Default)

    /** Takes [videoId] out of History, every day. */
    fun remove(videoId: String) {
        writes.trySend { dao.deleteVideo(videoId) }
    }

    /** Takes one day's entry out of History. */
    fun remove(entry: HistoryEntry) {
        writes.trySend { dao.deleteEntry(entry.video.id, entry.day) }
    }

    fun clear() {
        writes.trySend { dao.clear() }
    }

    /** Takes every Bible chapter out of History; videos and audio stay. */
    fun clearBible() {
        writes.trySend { dao.clearBible() }
    }
}

package app.jwpocket.core.data

import app.jwpocket.core.data.db.FavoriteDao
import app.jwpocket.core.data.db.FavoriteEntity
import app.jwpocket.core.data.db.ProgressDao
import app.jwpocket.core.data.db.ProgressEntity
import app.jwpocket.core.data.db.RunChapterEntity
import app.jwpocket.core.model.Video
import app.jwpocket.core.network.PocketJson
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.concurrent.ConcurrentHashMap

/** How far the person got in a video. */
data class WatchState(
    val video: Video,
    val positionMs: Long,
    val durationMs: Long,
    val finished: Boolean,
    val updatedAt: Long,
) {
    val fraction: Float get() = if (durationMs > 0) (positionMs.toFloat() / durationMs).coerceIn(0f, 1f) else 0f
    val remainingMs: Long get() = (durationMs - positionMs).coerceAtLeast(0)
    val canResume: Boolean get() = !finished && positionMs > 0
}

internal fun Video.toJson(): String = runCatching { PocketJson.encodeToString(Video.serializer(), this) }.getOrDefault("")
internal fun String.toVideo(): Video? = runCatching { PocketJson.decodeFromString(Video.serializer(), this) }.getOrNull()

/** What [ProgressRepository.markNotHeard] changed, to put back. */
class NotHeard internal constructor(internal val mark: RunChapterEntity?, internal val rows: List<ProgressEntity>)

/**
 * Resume positions and watched marks. Kept in memory as a map (players read it
 * synchronously when they start) and saved in the database. What is played also
 * goes into [history] (by day, kept), when the app has one.
 */
class ProgressRepository(
    private val dao: ProgressDao,
    private val runs: ReadingRunsRepository,
    private val history: HistoryRepository?,
    private val scope: CoroutineScope,
) {

    /** videoId -> state, newest first. Each language version (a Bible chapter in Slovak or English) is tracked on its own. */
    val states: StateFlow<Map<String, WatchState>> = dao.observeAll()
        .map { rows ->
            val byId = LinkedHashMap<String, WatchState>()
            for (row in rows) {
                val video = row.videoJson.toVideo() ?: continue
                // By the video's own id: rows 1.12.0 saved under a language-free Bible key count for their language.
                byId.putIfAbsent(video.id, WatchState(video, row.positionMs, row.durationMs, row.finished, row.updatedAt))
            }
            byId
        }
        .stateIn(scope, SharingStarted.Eagerly, emptyMap())

    init {
        // 1.12.0 kept one row per Bible chapter for every language ("bible:1:1"); give each back to its language.
        scope.launch {
            dao.observeAll().first().filter { isSharedBibleKey(it.videoId) }.forEach { row ->
                val video = row.videoJson.toVideo() ?: return@forEach
                if (dao.get(video.id) == null) dao.upsert(row.copy(videoId = video.id))
                dao.delete(row.videoId)
            }
        }
    }

    /** Started but not finished, most recent first. Bible chapters have their own place (the Bible tab). */
    val continueWatching: Flow<List<WatchState>> = states.map { map -> map.values.filter { it.canResume && !it.video.isBible } }

    /** Videos and audio watched or started, most recent first (the TV's History; Bible chapters are in the Bible tab). */
    val recent: Flow<List<WatchState>> = states.map { map -> map.values.filter { !it.video.isBible } }

    fun resumePositionMs(videoId: String): Long = states.value[videoId]?.takeIf { it.canResume }?.positionMs ?: 0L

    /** The spot (position, finished) last put in History for each video in this process. */
    private val recorded = ConcurrentHashMap<String, Pair<Long, Boolean>>()

    /**
     * Records a position. Under 5 s nothing is worth resuming; within the last
     * 5 % (or 20 s) the video counts as finished and leaves Continue Watching.
     * A Bible chapter heard to the end counts in the current reading run (the
     * first time only, whatever the language). Once heard to the end in this run
     * in a language, hearing it again in that language leaves no trace (it doesn't
     * become "started" again; a chapter marked by hand gets the date); each
     * language keeps its own position. One heard only in an earlier run is heard afresh.
     * History gets everything played past the first 5 s, hearings again included.
     */
    fun save(video: Video, positionMs: Long, durationMs: Long) {
        if (durationMs <= 0) return
        val chapter = ChapterRef.of(video)
        val finished = positionMs >= durationMs * 0.95 || durationMs - positionMs < 20_000
        // Not when nothing moved (a pause, then the app closing, saves the same spot again, maybe on a later day).
        // At the end the saved row says 0: only the spot recorded last tells a second save from a hearing again.
        val spot = positionMs to finished
        val saved = states.value[video.id]
        val moved = recorded[video.id] != spot && (finished || saved == null || saved.positionMs != positionMs || saved.finished)
        if (moved && (finished || positionMs >= 5_000)) {
            recorded[video.id] = spot
            history?.record(video, positionMs, durationMs, finished)
        }
        val runsNow = runs.state.value
        if (chapter != null && chapter.key in runsNow.currentHeard && states.value[video.id]?.finished == true) {
            val byHand = runsNow.current?.let { runsNow.marks(it.id)[chapter.key]?.heardAt == null } == true
            if (finished && byHand) {
                // Heard after being marked by hand: now it has a date and is the last one listened to.
                upsert(video, 0, durationMs, finished = true)
                runs.record(chapter, heardAt = System.currentTimeMillis())
            }
            return
        }
        // A chapter finished in an earlier run starts over like one never played.
        val known = states.value[video.id]?.takeIf { chapter == null || !it.finished }
        if (!finished && positionMs < 5_000 && known == null) return
        upsert(video, if (finished) 0 else positionMs, durationMs, finished)
        if (finished && chapter != null) runs.record(chapter, heardAt = System.currentTimeMillis())
    }

    /**
     * Marks [video] as watched (heard) without playing it. It keeps the time it
     * was last played (none if never), so it doesn't become "the last one
     * listened to". A Bible chapter counts in the current run, without a date.
     */
    fun markFinished(video: Video) {
        upsert(video, 0, video.durationMs.coerceAtLeast(1), finished = true, updatedAt = states.value[video.id]?.updatedAt ?: 0L)
        ChapterRef.of(video)?.let { runs.record(it, heardAt = null) }
    }

    /**
     * [book] [chapter] is not heard in the current run any more, and not finished in
     * any language either (as if never played to the end; when it was last played
     * stays), so Continue offers it again. Returns what changed, for [restore].
     */
    fun markNotHeard(book: Int, chapter: Int): Deferred<NotHeard> = scope.async {
        var rows = emptyList<ProgressEntity>()
        val mark = runs.unmark(book, chapter) {
            rows = states.value.values
                .filter { s -> s.finished && ChapterRef.of(s.video)?.let { it.book == book && it.chapter == chapter } == true }
                .map { s -> ProgressEntity(s.video.id, s.video.toJson(), s.positionMs, s.durationMs, true, s.updatedAt) }
            rows.forEach { dao.upsert(it.copy(positionMs = 0, finished = false)) }
        }.await()
        NotHeard(mark, rows)
    }

    fun restore(notHeard: NotHeard): Deferred<Unit> =
        runs.restoreChapter(notHeard.mark) { notHeard.rows.forEach { dao.upsert(it) } }

    private fun upsert(video: Video, positionMs: Long, durationMs: Long, finished: Boolean, updatedAt: Long = System.currentTimeMillis()) {
        val entity = ProgressEntity(
            videoId = video.id,
            videoJson = video.toJson(),
            positionMs = positionMs,
            durationMs = durationMs,
            finished = finished,
            updatedAt = updatedAt,
        )
        scope.launch { dao.upsert(entity) }
    }

    /** Forgets the position and the watched mark: the video leaves Continue Watching (History is separate). */
    fun remove(videoId: String) {
        scope.launch { dao.delete(videoId) }
    }

    /** "bible:1:1": a chapter without its language, as 1.12.0 saved them (chapter ids are "bible:<language>:1:1"). */
    private fun isSharedBibleKey(videoId: String): Boolean =
        videoId.startsWith(Video.BIBLE_PREFIX) && videoId.removePrefix(Video.BIBLE_PREFIX).split(':').size == 2
}

class FavoritesRepository(private val dao: FavoriteDao, private val scope: CoroutineScope) {

    val favorites: StateFlow<List<Video>> = dao.observeAll()
        .map { rows -> rows.mapNotNull { it.videoJson.toVideo() } }
        .stateIn(scope, SharingStarted.Eagerly, emptyList())

    val ids: StateFlow<Set<String>> = favorites.map { list -> list.mapTo(HashSet()) { it.id } as Set<String> }
        .stateIn(scope, SharingStarted.Eagerly, emptySet())

    fun toggle(video: Video) {
        scope.launch {
            if (dao.exists(video.id)) dao.delete(video.id)
            else dao.insert(FavoriteEntity(video.id, video.toJson(), System.currentTimeMillis()))
        }
    }
}

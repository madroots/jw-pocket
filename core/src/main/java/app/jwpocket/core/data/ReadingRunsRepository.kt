package app.jwpocket.core.data

import app.jwpocket.core.data.db.RunChapterEntity
import app.jwpocket.core.data.db.RunDao
import app.jwpocket.core.data.db.RunEntity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.TimeZone

/** What [ReadingRunsRepository.startRun] changed, to undo it. */
class StartedRun internal constructor(internal val runId: Long, internal val previous: RunEntity?)

/** A deleted run (or the cleared current run) with its chapters, to put back. */
class DeletedRun internal constructor(internal val run: RunEntity, internal val chapters: List<RunChapterEntity>)

/**
 * Reading runs: each run counts every Bible chapter once, whatever the language.
 * Runs are started by hand; the very first one is made when the first chapter is heard.
 * Writes run in the app's scope (they finish even if the screen closes) and one at a time.
 *
 * @param transaction runs a block in one database transaction.
 */
class ReadingRunsRepository(
    private val dao: RunDao,
    private val scope: CoroutineScope,
    private val transaction: suspend (suspend () -> Unit) -> Unit,
    private val now: () -> Long = System::currentTimeMillis,
    private val zone: () -> TimeZone = TimeZone::getDefault,
) {
    val state: StateFlow<RunsState> = combine(dao.observeRuns(), dao.observeChapters(), RunsState::of)
        .stateIn(scope, SharingStarted.Eagerly, RunsState.EMPTY)

    private val lock = Mutex()

    /** The runs once read from the database (at start-up [state] is empty for a moment). */
    suspend fun loaded(): RunsState = state.first { it !== RunsState.EMPTY }

    /** Runs [block] in one transaction: if it throws, nothing it wrote stays, and the Deferred fails. */
    private fun <T> write(block: suspend () -> T): Deferred<T> = scope.async {
        lock.withLock {
            var result: Any? = null
            transaction { result = block() }
            @Suppress("UNCHECKED_CAST")
            result as T
        }
    }

    /** The current run; the first one (named after this year) when there is none yet. */
    private suspend fun currentRun(): RunEntity = dao.current() ?: RunEntity(
        name = RunNames.default(RunsState.yearOf(now(), zone()), dao.names()),
        color = RunColors.FIRST,
        startedAt = now(),
        endedAt = null,
        showPrevious = true,
    ).let { it.copy(id = dao.insertRun(it)) }

    /**
     * [chapter] was heard to the end ([heardAt]), or marked as heard by hand (null):
     * it counts in the current run, once, whatever the language.
     */
    fun record(chapter: ChapterRef, heardAt: Long?): Deferred<Unit> = write {
        val run = currentRun()
        val old = dao.chapter(run.id, chapter.book, chapter.chapter)
        RunMark.merge(old?.let { RunMark(it.heardAt, it.language) }, heardAt, chapter.language)?.let { mark ->
            dao.putChapters(listOf(RunChapterEntity(run.id, chapter.book, chapter.chapter, mark.heardAt, mark.language)))
        }
    }

    /** [book] [chapter] is no longer heard in the current run; returns what it was, for [restoreChapter]. */
    fun unmark(book: Int, chapter: Int): Deferred<RunChapterEntity?> = write {
        val run = dao.current() ?: return@write null
        dao.chapter(run.id, book, chapter)?.also { dao.deleteChapter(run.id, book, chapter) }
    }

    fun restoreChapter(row: RunChapterEntity): Deferred<Unit> = write {
        if (dao.run(row.runId) != null) dao.putChapters(listOf(row))
    }

    /** Ends the current run and starts [name] in [color]: its counter starts at 0. */
    fun startRun(name: String, color: Int, showPrevious: Boolean): Deferred<StartedRun> = write {
        val previous = dao.current()
        val at = now()
        if (previous != null) dao.updateRun(previous.copy(endedAt = at))
        val clean = name.trim().take(RunNames.MAX_LENGTH).ifEmpty { RunNames.default(RunsState.yearOf(at, zone()), dao.names()) }
        val id = dao.insertRun(RunEntity(name = clean, color = RunColors.valid(color), startedAt = at, endedAt = null, showPrevious = showPrevious))
        StartedRun(id, previous)
    }

    /**
     * Back to before [started]: the new run goes, the previous one is current again.
     * Chapters heard in the new run meanwhile count in the previous one (where not heard yet).
     */
    fun undoStart(started: StartedRun): Deferred<Unit> = write {
        started.previous?.let { dao.moveChapters(from = started.runId, to = it.id) }
        dao.deleteChapters(started.runId)
        dao.deleteRun(started.runId)
        started.previous?.let { dao.updateRun(it) }
    }

    fun rename(runId: Long, name: String): Deferred<Unit> = write {
        val clean = name.trim().take(RunNames.MAX_LENGTH)
        if (clean.isNotEmpty()) dao.run(runId)?.let { dao.updateRun(it.copy(name = clean)) }
    }

    fun recolor(runId: Long, color: Int): Deferred<Unit> = write {
        dao.run(runId)?.let { dao.updateRun(it.copy(color = RunColors.valid(color))) }
    }

    /**
     * Deletes a past run with its chapters. The current run is cleared instead (its
     * counter starts again at 0, from today), so chapters always have a run to count in.
     */
    fun delete(runId: Long): Deferred<DeletedRun?> = write {
        val run = dao.run(runId) ?: return@write null
        val deleted = DeletedRun(run, dao.chapters(runId))
        dao.deleteChapters(runId)
        if (run.endedAt == null) dao.updateRun(run.copy(startedAt = now())) else dao.deleteRun(runId)
        deleted
    }

    fun restore(deleted: DeletedRun): Deferred<Unit> = write {
        dao.restoreRun(deleted.run)
        dao.putChapters(deleted.chapters)
    }
}

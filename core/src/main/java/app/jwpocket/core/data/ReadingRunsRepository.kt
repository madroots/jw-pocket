package app.jwpocket.core.data

import app.jwpocket.core.data.db.RunChapterEntity
import app.jwpocket.core.data.db.RunDao
import app.jwpocket.core.data.db.RunEntity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.TimeZone

/** What [ReadingRunsRepository.startRun] changed, to undo it. */
class StartedRun internal constructor(internal val runId: Long, internal val previous: RunEntity?)

/**
 * What [ReadingRunsRepository.delete] removed, to undo it: the run and its chapters, and, when it was
 * the current run, the run made current instead ([previous], with its chapters as they were then).
 */
class DeletedRun internal constructor(
    internal val run: RunEntity,
    internal val chapters: List<RunChapterEntity>,
    internal val previous: RunEntity?,
    internal val previousChapters: List<RunChapterEntity>,
) {
    val runId: Long get() = run.id

    /** The run that is current again because the current run was deleted; null when a past run was deleted. */
    val madeCurrent: Long? get() = previous?.id
}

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
    val state: StateFlow<RunsState> = dao.observeAll().map(RunsState::of)
        .stateIn(scope, SharingStarted.Eagerly, RunsState.EMPTY)

    private val lock = Mutex()

    /**
     * The last delete of the current run, while it can still be undone, and every chapter recorded
     * since (heard again in the run made current too, where it changed nothing): Undo counts them
     * in the restored run. Only touched under [lock].
     */
    private var pending: Pair<DeletedRun, MutableList<RunChapterEntity>>? = null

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
        showPrevious = false,
    ).let { it.copy(id = dao.insertRun(it)) }

    /**
     * [chapter] was heard to the end ([heardAt]), or marked as heard by hand (null):
     * it counts in the current run, once, whatever the language.
     */
    fun record(chapter: ChapterRef, heardAt: Long?): Deferred<Unit> = write {
        pending?.second?.add(RunChapterEntity(0, chapter.book, chapter.chapter, heardAt, chapter.language))
        val run = currentRun()
        val old = dao.chapter(run.id, chapter.book, chapter.chapter)
        RunMark.merge(old?.let { RunMark(it.heardAt, it.language) }, heardAt, chapter.language)?.let { mark ->
            dao.putChapters(listOf(RunChapterEntity(run.id, chapter.book, chapter.chapter, mark.heardAt, mark.language)))
        }
    }

    /**
     * [book] [chapter] is no longer heard in the current run; returns what it was, for [restoreChapter].
     * [alongside] runs in the same transaction (other tables' changes that go with it): it must
     * call DAO functions directly, never launch other coroutines or call back into this repository
     * (its lock isn't reentrant).
     */
    fun unmark(book: Int, chapter: Int, alongside: suspend () -> Unit = {}): Deferred<RunChapterEntity?> = write {
        val row = dao.current()?.let { run -> dao.chapter(run.id, book, chapter)?.also { dao.deleteChapter(run.id, book, chapter) } }
        alongside()
        row
    }

    /** Puts back what [unmark] returned (unless its run is gone), with [alongside] in the same transaction. */
    fun restoreChapter(row: RunChapterEntity?, alongside: suspend () -> Unit = {}): Deferred<Unit> = write {
        if (row != null && dao.run(row.runId) != null) dao.putChapters(listOf(row))
        alongside()
    }

    /** Ends the current run and starts [name] in [color]: its counter starts at 0. */
    fun startRun(name: String, color: Int): Deferred<StartedRun> = write {
        pending = null
        val previous = dao.current()
        val at = now()
        if (previous != null) dao.updateRun(previous.copy(endedAt = at))
        val clean = name.trim().take(RunNames.MAX_LENGTH).ifEmpty { RunNames.default(RunsState.yearOf(at, zone()), dao.names()) }
        val id = dao.insertRun(RunEntity(name = clean, color = RunColors.valid(color), startedAt = at, endedAt = null, showPrevious = false))
        StartedRun(id, previous)
    }

    /**
     * Back to before [started]: the new run goes, the previous one is current again.
     * Chapters heard in the new run meanwhile count in the previous one (where not heard yet).
     * False (nothing changed) when the new run isn't the current one any more or the one before
     * was deleted meanwhile, or for the very first run once chapters were heard in it.
     */
    fun undoStart(started: StartedRun): Deferred<Boolean> = write {
        val previous = started.previous
        if (dao.current()?.id != started.runId) return@write false
        if (previous != null && dao.run(previous.id) == null) return@write false
        pending = null
        if (previous == null) {
            // The first run: chapters heard in it meanwhile would count nowhere, so it stays.
            if (dao.chapters(started.runId).isNotEmpty()) return@write false
        } else {
            dao.moveChapters(from = started.runId, to = previous.id)
            dao.dateHandMarks(from = started.runId, to = previous.id)
        }
        dao.deleteChapters(started.runId)
        dao.deleteRun(started.runId)
        // Current again, as it is now: a rename or recolour made meanwhile stays.
        previous?.let { dao.run(it.id)?.let { now -> dao.updateRun(now.copy(endedAt = it.endedAt)) } }
        true
    }

    /** Renames and recolours a run (past or current); an empty [name] keeps the old one. Its chapters stay. */
    fun edit(runId: Long, name: String, color: Int): Deferred<Unit> = write {
        val run = dao.run(runId) ?: return@write
        dao.updateRun(run.copy(name = name.trim().take(RunNames.MAX_LENGTH).ifEmpty { run.name }, color = RunColors.valid(color)))
    }

    /**
     * Deletes [runId] with its heard chapters; History (a table of its own) stays. The only run
     * can't be deleted (null). Deleting the current run makes the most recent earlier run current again.
     */
    fun delete(runId: Long): Deferred<DeletedRun?> = write {
        val run = dao.run(runId) ?: return@write null
        val others = dao.runs().filter { it.id != runId }
        if (others.isEmpty()) return@write null
        val previous = if (run.endedAt == null) others.maxWith(compareBy<RunEntity>({ it.startedAt }, { it.id })) else null
        val deleted = DeletedRun(run, dao.chapters(runId), previous, previous?.let { dao.chapters(it.id) }.orEmpty())
        previous?.let { dao.updateRun(it.copy(endedAt = null)) }
        dao.deleteChapters(runId)
        dao.deleteRun(runId)
        pending = if (previous != null) deleted to mutableListOf() else null
        deleted
    }

    /**
     * Back to before [deleted]: the run returns with its name, colour and chapters. A deleted current run
     * is current again, and chapters heard meanwhile (they counted in the run made current) count in it.
     * False (nothing changed) when it is back already, or when the current run changed meanwhile (a run was started).
     */
    fun undoDelete(deleted: DeletedRun): Deferred<Boolean> = write {
        if (dao.run(deleted.run.id) != null) return@write false
        val previous = deleted.previous
        val logged = pending?.takeIf { it.first === deleted }?.second.orEmpty()
        val meanwhile = if (previous != null) {
            val now = dao.current()
            if (now?.id != previous.id) return@write false
            pending = null
            // Ended again, as it is now: a rename or recolour made meanwhile stays.
            dao.updateRun(now.copy(endedAt = previous.endedAt))
            val before = deleted.previousChapters.associateBy { RunKey.of(it.book, it.chapter) }
            dao.chapters(previous.id).filter { it != before[RunKey.of(it.book, it.chapter)] }.onEach { row ->
                before[RunKey.of(row.book, row.chapter)]?.let { dao.putChapters(listOf(it)) } ?: dao.deleteChapter(previous.id, row.book, row.chapter)
            }
        } else emptyList()
        dao.insertRun(deleted.run)
        val chapters = deleted.chapters.associateByTo(HashMap()) { RunKey.of(it.book, it.chapter) }
        (meanwhile + logged).forEach { row ->
            val key = RunKey.of(row.book, row.chapter)
            RunMark.merge(chapters[key]?.let { RunMark(it.heardAt, it.language) }, row.heardAt, row.language)?.let { mark ->
                chapters[key] = RunChapterEntity(deleted.run.id, row.book, row.chapter, mark.heardAt, mark.language)
            }
        }
        dao.putChapters(chapters.values.toList())
        true
    }
}

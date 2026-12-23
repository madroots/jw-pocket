package app.jwpocket.core.data

import androidx.room.Room
import androidx.room.withTransaction
import androidx.test.core.app.ApplicationProvider
import app.jwpocket.core.data.db.PocketDatabase
import app.jwpocket.core.model.Video
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.util.TimeZone

/** Reading runs on a real (in-memory) database: what the Bible tab and the Reading runs sheet rely on. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ReadingRunsRepositoryTest {

    private val db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), PocketDatabase::class.java).build()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var clock = JAN_2_2026
    private val runs = ReadingRunsRepository(
        db.runs(), scope, transaction = { block -> db.withTransaction { block() } }, now = { clock }, zone = { TimeZone.getTimeZone("UTC") },
    )
    private val progress = ProgressRepository(db.progress(), runs, scope)

    @After
    fun close() {
        scope.cancel()
        db.close()
    }

    private fun chapter(language: String, book: Int, chapter: Int) = ChapterRef(language, book, chapter)

    private suspend fun until(condition: (RunsState) -> Boolean): RunsState = withTimeout(5_000) { runs.state.first(condition) }

    @Test
    fun theFirstChapterHeardStartsARunNamedAfterTheYear() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = clock).await()
        val state = until { it.currentHeard.isNotEmpty() }
        assertEquals("2026", state.current!!.name)
        assertEquals(RunColors.FIRST, state.current!!.color)
        assertEquals(setOf(RunKey.of(1, 1)), state.currentHeard)
    }

    @Test
    fun aChapterHeardInTwoLanguagesCountsOnceWithTheFirstLanguage() = runBlocking {
        runs.record(chapter("V", 43, 3), heardAt = JAN_2_2026).await()
        runs.record(chapter("E", 43, 3), heardAt = JAN_3_2026).await()
        val state = until { it.currentHeard.isNotEmpty() }
        val run = state.current!!.id
        assertEquals(1, state.count(run))
        assertEquals(RunMark(JAN_2_2026, "V"), state.marks(run)[RunKey.of(43, 3)])
    }

    @Test
    fun startingARunCanBeUndoneAndTheOldRunKeepsEverything() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        runs.record(chapter("E", 1, 2), heardAt = null).await()
        val first = until { it.count(it.current?.id ?: -1) == 2 }.current!!
        clock = JAN_3_2026
        val started = runs.startRun(" 2027 ", color = 0, showPrevious = true).await()
        var state = until { it.current?.id != first.id }
        assertEquals("2027", state.current!!.name)
        assertEquals(0, state.count(state.current!!.id))
        assertEquals(JAN_3_2026, state.runs.first { it.id == first.id }.endedAt)
        // Heard again in the new run: counts there, the old run keeps its own date.
        runs.record(chapter("V", 1, 1), heardAt = JAN_3_2026).await()
        state = until { it.currentHeard.isNotEmpty() }
        assertEquals(listOf(JAN_3_2026, JAN_2_2026), state.history(RunKey.of(1, 1)).map { it.second.heardAt })

        runs.undoStart(started).await()
        state = until { it.current?.id == first.id }
        assertEquals(1, state.runs.size)
        assertNull(state.current!!.endedAt)
        assertEquals(setOf(RunKey.of(1, 1), RunKey.of(1, 2)), state.currentHeard)
    }

    @Test
    fun aDeletedRunComesBackWithUndo() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        val first = until { it.currentHeard.isNotEmpty() }.current!!
        runs.startRun("2027", color = 0, showPrevious = true).await()
        until { it.runs.size == 2 }
        val deleted = runs.delete(first.id).await()!!
        assertEquals(1, until { it.runs.size == 1 }.runs.size)
        runs.restore(deleted).await()
        val state = until { it.runs.size == 2 && it.count(first.id) == 1 }
        assertEquals(first.id, state.runs.first().id)

        // The current run is cleared instead of deleted; undo brings its chapters back.
        runs.record(chapter("E", 2, 1), heardAt = JAN_3_2026).await()
        val current = until { it.currentHeard.isNotEmpty() }.current!!
        clock = JAN_3_2026
        val cleared = runs.delete(current.id).await()!!
        assertEquals(current.id, until { it.currentHeard.isEmpty() }.current!!.id)
        runs.restore(cleared).await()
        assertEquals(setOf(RunKey.of(2, 1)), until { it.currentHeard.isNotEmpty() }.currentHeard)
    }

    @Test
    fun unmarkingCanBeUndone() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        until { it.currentHeard.isNotEmpty() }
        val row = runs.unmark(1, 1).await()!!
        until { it.currentHeard.isEmpty() }
        runs.restoreChapter(row).await()
        val state = until { it.currentHeard.isNotEmpty() }
        assertEquals(RunMark(JAN_2_2026, "E"), state.marks(state.current!!.id)[RunKey.of(1, 1)])
    }

    @Test
    fun hearingAChapterToTheEndCountsInTheRunAndOnlyOncePerRun() = runBlocking {
        val genesis1 = Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:1", title = "Genesis 1", duration = 300.0)
        progress.save(genesis1, 299_000, 300_000)
        var state = until { it.currentHeard.isNotEmpty() }
        val firstRun = state.current!!.id
        // Heard again in Slovak in the same run: still one chapter.
        val slovak = Video(naturalKey = "${Video.BIBLE_PREFIX}V:1:1", title = "Genezis 1", duration = 300.0)
        progress.save(slovak, 299_000, 300_000)
        // Marked by hand in this run: counts, without a date.
        progress.markFinished(Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:2", title = "Genesis 2", duration = 300.0))
        state = until { it.count(firstRun) == 2 }
        assertNull(state.marks(firstRun)[RunKey.of(1, 2)]!!.heardAt)
        assertEquals("E", state.marks(firstRun)[RunKey.of(1, 1)]!!.language)

        // In a new run the same chapter is heard afresh and counts again.
        runs.startRun("2027", color = 0, showPrevious = true).await()
        until { it.current!!.id != firstRun }
        // Slovak Genesis 1 left no trace (heard in that run): two rows.
        withTimeout(5_000) { progress.states.first { it.size == 2 } }
        progress.save(slovak, 120_000, 300_000)
        // Started again: it can be continued (a chapter finished in an earlier run isn't "heard" now).
        withTimeout(5_000) { progress.states.first { it[slovak.id]?.canResume == true } }
        progress.save(slovak, 299_000, 300_000)
        state = until { it.currentHeard.isNotEmpty() }
        assertEquals("V", state.marks(state.current!!.id)[RunKey.of(1, 1)]!!.language)
        assertEquals(2, state.count(firstRun)) // the old run keeps its chapters
    }

    private companion object {
        const val JAN_2_2026 = 1767312000000L
        const val JAN_3_2026 = 1767398400000L
    }
}

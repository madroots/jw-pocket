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
    private val history = HistoryRepository(db.history(), scope, zone = { TimeZone.getTimeZone("UTC") })
    private val progress = ProgressRepository(db.progress(), runs, history, scope)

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
        val started = runs.startRun(" 2027 ", color = 0).await()
        var state = until { it.current?.id != first.id }
        assertEquals("2027", state.current!!.name)
        assertEquals(0, state.count(state.current!!.id))
        assertEquals(JAN_3_2026, state.runs.first { it.id == first.id }.endedAt)
        // Heard again in the new run: counts there, the old run keeps its own date.
        runs.record(chapter("V", 1, 1), heardAt = JAN_3_2026).await()
        state = until { it.currentHeard.isNotEmpty() }
        assertEquals(listOf(JAN_3_2026, JAN_2_2026), state.history(RunKey.of(1, 1)).map { it.second.heardAt })
        // Heard while the Undo snackbar shows: it must not be lost.
        runs.record(chapter("E", 3, 1), heardAt = JAN_3_2026).await()

        runs.undoStart(started).await()
        state = until { it.current?.id == first.id }
        assertEquals(1, state.runs.size)
        assertNull(state.current!!.endedAt)
        assertEquals(setOf(RunKey.of(1, 1), RunKey.of(1, 2), RunKey.of(3, 1)), state.currentHeard)
        // The old run's first hearing stays.
        assertEquals(RunMark(JAN_2_2026, "E"), state.marks(first.id)[RunKey.of(1, 1)])
    }

    @Test
    fun markingNotHeardOffersTheChapterAgainAndUndoPutsItBack(): Unit = runBlocking {
        val genesis1 = Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:1", title = "Genesis 1", duration = 300.0)
        progress.save(genesis1, 299_000, 300_000)
        val before = until { it.currentHeard.isNotEmpty() }
        val mark = before.marks(before.current!!.id).getValue(RunKey.of(1, 1))
        val playedAt = withTimeout(5_000) { progress.states.first { it[genesis1.id]?.finished == true } }.getValue(genesis1.id).updatedAt

        val undo = progress.markNotHeard(1, 1).await()
        assertEquals(emptySet<Int>(), until { it.currentHeard.isEmpty() }.currentHeard)
        val states = withTimeout(5_000) { progress.states.first { it[genesis1.id]?.finished == false } }
        assertEquals(playedAt, states.getValue(genesis1.id).updatedAt)
        val chapters = listOf(1, 2).map { BibleChapter("E", 1, it, "Genesis", Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:$it", title = "Genesis $it"), emptyList()) }
        assertEquals(1, BibleProgress.next(states, chapters, emptySet())!!.first.chapter)

        progress.restore(undo)
        val state = until { it.currentHeard.isNotEmpty() }
        assertEquals(mark, state.marks(state.current!!.id)[RunKey.of(1, 1)])
        withTimeout(5_000) { progress.states.first { it[genesis1.id]?.finished == true } }
    }

    @Test
    fun aChapterMarkedByHandGetsTheDateWhenHeardInTheSameLanguage(): Unit = runBlocking {
        val genesis2 = Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:2", title = "Genesis 2", duration = 300.0)
        progress.markFinished(genesis2)
        until { it.currentHeard.isNotEmpty() }
        withTimeout(5_000) { progress.states.first { it[genesis2.id]?.finished == true } }
        progress.save(genesis2, 299_000, 300_000)
        val state = until { s -> s.current?.let { s.marks(it.id)[RunKey.of(1, 2)]?.heardAt } != null }
        assertEquals("E", state.marks(state.current!!.id)[RunKey.of(1, 2)]!!.language)
        // And it is now the last one listened to (Continue goes on after it).
        withTimeout(5_000) { progress.states.first { (it[genesis2.id]?.updatedAt ?: 0) > 0 } }
    }

    @Test
    fun undoingTheFirstRunKeepsItWhenChaptersWereHeardMeanwhile(): Unit = runBlocking {
        val started = runs.startRun("Mine", color = 0).await()
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        runs.undoStart(started).await()
        val mine = db.runs().current()!!
        assertEquals("Mine", mine.name)
        assertEquals(1, db.runs().chapters(mine.id).size)
        // Without chapters it goes.
        val other = runs.startRun("Other", color = 1).await()
        runs.undoStart(other).await()
        assertEquals(mine.id, db.runs().current()!!.id)
        assertNull(db.runs().run(mine.id)!!.endedAt)
        assertNull(db.runs().run(other.runId))
    }

    @Test
    fun undoingARunDatesHandMarksOfThePreviousRun(): Unit = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = null).await()
        val first = until { it.currentHeard.isNotEmpty() }.current!!
        val started = runs.startRun("2027", color = 0).await()
        until { it.current?.id != first.id }
        runs.record(chapter("V", 1, 1), heardAt = JAN_3_2026).await()
        runs.undoStart(started).await()
        val row = db.runs().chapter(first.id, 1, 1)!!
        assertEquals(JAN_3_2026 to "V", row.heardAt to row.language)
    }

    @Test
    fun aSecondLanguageKeepsItsOwnPositionButCountsOnce(): Unit = runBlocking {
        progress.save(Video(naturalKey = "${Video.BIBLE_PREFIX}E:43:3", title = "John 3", duration = 300.0), 299_000, 300_000)
        until { it.currentHeard.isNotEmpty() }
        val slovak = Video(naturalKey = "${Video.BIBLE_PREFIX}V:43:3", title = "Ján 3", duration = 300.0)
        progress.save(slovak, 120_000, 300_000)
        assertEquals(120_000L, withTimeout(5_000) { progress.states.first { it[slovak.id] != null } }.getValue(slovak.id).positionMs)
        progress.save(slovak, 299_000, 300_000)
        withTimeout(5_000) { progress.states.first { it[slovak.id]?.finished == true } }
        val state = runs.state.value
        assertEquals(1, state.count(state.current!!.id))
        assertEquals("E", state.marks(state.current!!.id)[RunKey.of(43, 3)]!!.language)
    }

    @Test
    fun aRunCanBeRenamedAndRecolouredAndKeepsItsChapters() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        val first = until { it.currentHeard.isNotEmpty() }.current!!
        val started = runs.startRun("2027", color = 2).await()
        until { it.runs.size == 2 }
        runs.edit(first.id, "  My first run ", color = 4).await()
        var state = until { it.past.firstOrNull()?.name == "My first run" }
        assertEquals(4, state.past.first().color)
        assertEquals(1, state.count(first.id))
        // An empty name keeps the old one; the current run can be edited too.
        runs.edit(state.current!!.id, " ", color = 5).await()
        state = until { it.current?.color == 5 }
        assertEquals("2027", state.current!!.name)
        // Too long a name is cut, an unknown colour falls back to a valid one, an unknown run changes nothing.
        runs.edit(state.current!!.id, "x".repeat(RunNames.MAX_LENGTH + 6), color = 99).await()
        state = until { it.current?.name?.length == RunNames.MAX_LENGTH }
        assertEquals(RunColors.valid(99), state.current!!.color)
        runs.edit(9_999, "Nobody", color = 1).await()
        runs.edit(state.current!!.id, "2027", color = 5).await()
        state = until { it.current?.name == "2027" }
        assertEquals(listOf("2027", "My first run"), state.runs.map { it.name }.sorted())
        // Undo of the new run (while its snackbar still shows) keeps the edit of the run before it.
        runs.undoStart(started).await()
        state = until { it.runs.size == 1 }
        assertEquals("My first run", state.current!!.name)
        assertEquals(4, state.current!!.color)
        assertNull(state.current!!.endedAt)
    }

    /** History and resume points as stored now (fresh queries, not a cached flow). */
    private suspend fun untouched() = db.history().observeAll().first() to db.progress().observeAll().first()

    @Test
    fun deletingAPastRunKeepsHistoryAndUndoBringsItBackWithItsChapters() = runBlocking {
        val genesis1 = Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:1", title = "Genesis 1", duration = 300.0)
        progress.save(genesis1, 299_000, 300_000)
        history.record(genesis1, 299_000, 300_000, finished = true, at = JAN_2_2026)
        runs.record(chapter("E", 1, 2), heardAt = null).await()
        val old = until { it.count(it.current?.id ?: -1) == 2 }.current!!
        runs.edit(old.id, "My first run", color = 3).await()
        clock = JAN_3_2026
        runs.startRun("2027", color = 1).await()
        runs.record(chapter("E", 2, 1), heardAt = JAN_3_2026).await()
        var state = until { it.current?.id != old.id && it.currentHeard.isNotEmpty() }
        val now = state.current!!
        val before = state.runs.first { it.id == old.id }
        val oldMarks = state.marks(old.id)
        val nowMarks = state.marks(now.id)
        withTimeout(20_000) { db.history().observeAll().first { it.isNotEmpty() } }
        withTimeout(20_000) { db.progress().observeAll().first { it.isNotEmpty() } }
        val stored = untouched()

        val deleted = runs.delete(old.id).await()!!
        assertNull(deleted.madeCurrent)
        state = until { it.runs.size == 1 }
        assertEquals(now.id, state.current!!.id)
        assertEquals(nowMarks, state.marks(now.id))
        assertEquals(stored, untouched())

        assertEquals(true, runs.undoDelete(deleted).await())
        state = until { it.runs.size == 2 }
        assertEquals(before, state.runs.first { it.id == old.id })
        assertEquals("My first run", before.name)
        assertEquals(3, before.color)
        assertEquals(oldMarks, state.marks(old.id))
        assertEquals(now, state.current)
        assertEquals(nowMarks, state.marks(now.id))
        // A second Undo changes nothing.
        assertEquals(false, runs.undoDelete(deleted).await())
        assertEquals(listOf(before, now), db.runs().runs().map { it.toRun() })
        assertEquals(stored, untouched())
    }

    @Test
    fun deletingTheCurrentRunMakesTheNewestEarlierRunCurrentAndUndoCountsWhatWasHeardMeanwhile() = runBlocking {
        runs.record(chapter("E", 5, 1), heardAt = JAN_2_2026).await()
        val first = until { it.currentHeard.isNotEmpty() }.current!!
        clock = JAN_3_2026
        runs.startRun("2027", color = 1).await()
        runs.record(chapter("E", 1, 1), heardAt = JAN_3_2026).await()
        runs.record(chapter("E", 1, 2), heardAt = null).await()
        runs.record(chapter("E", 2, 2), heardAt = JAN_3_2026).await()
        val middle = until { it.current?.id != first.id && it.currentHeard.size == 3 }.current!!
        clock = JAN_4_2026
        runs.startRun("2028", color = 2).await()
        runs.record(chapter("V", 1, 1), heardAt = JAN_4_2026).await()
        var state = until { it.current?.id !in setOf(first.id, middle.id) && it.currentHeard.isNotEmpty() }
        val last = state.current!!
        val firstMarks = state.marks(first.id)
        val middleMarks = state.marks(middle.id)
        history.record(Video(naturalKey = "${Video.BIBLE_PREFIX}V:1:1", title = "Genezis 1", duration = 300.0), 300_000, 300_000, finished = true, at = JAN_4_2026)
        withTimeout(20_000) { db.history().observeAll().first { it.isNotEmpty() } }
        val stored = untouched()

        val deleted = runs.delete(last.id).await()!!
        assertEquals(middle.id, deleted.madeCurrent)
        state = until { it.current?.id == middle.id }
        assertEquals(listOf(first.id, middle.id), state.runs.map { it.id })
        assertNull(state.current!!.endedAt)
        assertEquals(JAN_3_2026, state.runs.first().endedAt)
        assertEquals(middleMarks.keys, state.currentHeard)
        assertEquals(stored, untouched())

        // While the Undo snackbar shows, in the run that is current again: a new chapter, a hand mark
        // heard for real, one it already had heard again (no change there), and a rename.
        runs.record(chapter("E", 3, 1), heardAt = JAN_4_2026).await()
        runs.record(chapter("E", 1, 2), heardAt = JAN_4_2026).await()
        runs.record(chapter("E", 2, 2), heardAt = JAN_4_2026).await()
        runs.edit(middle.id, "Renamed", color = 4).await()
        until { it.current?.name == "Renamed" && it.currentHeard.size == 4 }

        assertEquals(true, runs.undoDelete(deleted).await())
        state = until { it.current?.id == last.id }
        assertEquals(listOf(first.id, middle.id, last.id), state.runs.map { it.id })
        assertEquals("2028", state.current!!.name)
        assertEquals(2, state.current!!.color)
        val back = state.runs.first { it.id == middle.id }
        assertEquals("Renamed", back.name)
        assertEquals(JAN_4_2026, back.endedAt)
        assertEquals(JAN_3_2026, state.runs.first().endedAt)
        // The run that was current again is as it was; what was heard meanwhile counts in the restored run.
        assertEquals(firstMarks, state.marks(first.id))
        assertEquals(middleMarks, state.marks(middle.id))
        assertEquals(
            mapOf(
                RunKey.of(1, 1) to RunMark(JAN_4_2026, "V"), RunKey.of(3, 1) to RunMark(JAN_4_2026, "E"),
                RunKey.of(1, 2) to RunMark(JAN_4_2026, "E"), RunKey.of(2, 2) to RunMark(JAN_4_2026, "E"),
            ),
            state.marks(last.id),
        )
        assertEquals(stored, untouched())
    }

    @Test
    fun theOnlyRunCantBeDeletedAndAnUndoTooLateChangesNothing() = runBlocking {
        runs.record(chapter("E", 1, 1), heardAt = JAN_2_2026).await()
        val only = until { it.currentHeard.isNotEmpty() }.current!!
        assertNull(runs.delete(only.id).await())
        assertNull(runs.delete(9_999).await())

        // A new run, deleted: the first is current again. Then another run is started: neither Undo applies any more.
        clock = JAN_3_2026
        val started = runs.startRun("2027", color = 1).await()
        val deleted = runs.delete(until { it.current?.id != only.id }.current!!.id).await()!!
        until { it.current?.id == only.id }
        clock = JAN_4_2026
        runs.startRun("2028", color = 2).await()
        val state = until { it.current?.name == "2028" }
        assertEquals(false, runs.undoDelete(deleted).await())
        assertEquals(false, runs.undoStart(started).await())
        val stored = db.runs().runs()
        assertEquals(listOf(only.id, state.current!!.id), stored.map { it.id })
        assertEquals(1, stored.count { it.endedAt == null })

        // The first run deleted too, the last one left can't be.
        runs.delete(only.id).await()!!
        assertEquals(listOf(state.current!!.id), db.runs().runs().map { it.id })
        assertNull(runs.delete(state.current!!.id).await())
        assertEquals(emptyList<Pair<ReadingRun, RunMark>>(), until { it.runs.size == 1 }.history(RunKey.of(1, 1)))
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
        runs.startRun("2027", color = 0).await()
        until { it.current!!.id != firstRun }
        // Each language keeps its own row: English and Slovak Genesis 1, Genesis 2.
        withTimeout(5_000) { progress.states.first { it.size == 3 } }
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
        const val JAN_4_2026 = 1767484800000L
    }
}

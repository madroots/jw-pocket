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
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.util.TimeZone

/** History on a real (in-memory) database: one entry per thing a day, kept, and separate from resume points and runs. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class HistoryRepositoryTest {

    private val db = Room.inMemoryDatabaseBuilder(ApplicationProvider.getApplicationContext(), PocketDatabase::class.java).build()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val utc = TimeZone.getTimeZone("UTC")
    private val runs = ReadingRunsRepository(db.runs(), scope, transaction = { block -> db.withTransaction { block() } }, zone = { utc })
    private val history = HistoryRepository(db.history(), scope, zone = { utc })
    private val progress = ProgressRepository(db.progress(), runs, history, scope)

    private val video = Video(naturalKey = "pub-x_E_1_VIDEO", title = "A video", duration = 600.0)
    private val genesis1 = Video(naturalKey = "${Video.BIBLE_PREFIX}E:1:1", title = "Genesis 1", duration = 300.0)

    @After
    fun close() {
        scope.cancel()
        db.close()
    }

    private suspend fun until(condition: (List<HistoryEntry>) -> Boolean): List<HistoryEntry> =
        // Generous: the first query also opens the database, slow on a busy build machine.
        withTimeout(20_000) { history.entries.first { it != null && condition(it) }!! }

    @Test
    fun oneEntryPerThingADayWithWhereItStoppedThatDay() = runBlocking {
        history.record(video, 60_000, 600_000, finished = false, at = DEC_24_2026_10H)
        history.record(video, 120_000, 600_000, finished = false, at = DEC_24_2026_11H)
        var entries = until { it.firstOrNull()?.state?.positionMs == 120_000L }
        assertEquals(1, entries.size)
        assertEquals(20261224, entries.single().day)

        // The next day is a new entry; the day before stays as it was.
        history.record(video, 300_000, 600_000, finished = false, at = DEC_25_2026_9H)
        entries = until { it.size == 2 }
        assertEquals(listOf(20261225 to 300_000L, 20261224 to 120_000L), entries.map { it.day to it.state.positionMs })
    }

    @Test
    fun writesKeepTheirOrderAndDaysFollowTheLocalMidnight() = runBlocking {
        // Many saves in a row: the last one is what stays.
        for (p in 1..50) history.record(video, p * 1_000L, 600_000, finished = false, at = DEC_24_2026_10H + p)
        assertEquals(50_000L, until { it.singleOrNull()?.state?.positionMs == 50_000L }.single().state.positionMs)

        // 23:30 and 00:30 in Bratislava are two days, though both are 24 Dec in UTC.
        val local = HistoryRepository(db.history(), scope, zone = { TimeZone.getTimeZone("Europe/Bratislava") })
        history.clear()
        until { it.isEmpty() }
        local.record(video, 10_000, 600_000, finished = false, at = DEC_24_2026_10H + 12 * HOUR + 30 * MINUTE) // 23:30 local
        local.record(video, 20_000, 600_000, finished = false, at = DEC_24_2026_10H + 13 * HOUR + 30 * MINUTE) // 00:30 local
        assertEquals(listOf(20261225, 20261224), until { it.size == 2 }.map { it.day })
    }

    @Test
    fun playedToTheEndStaysForTheDay() = runBlocking {
        history.record(video, 600_000, 600_000, finished = true, at = DEC_24_2026_10H)
        until { it.singleOrNull()?.state?.finished == true }
        // The start heard again the same day: still "played to the end", and newest first.
        history.record(video, 30_000, 600_000, finished = false, at = DEC_24_2026_11H)
        val entry = until { it.singleOrNull()?.state?.updatedAt == DEC_24_2026_11H }.single()
        assertEquals(true, entry.state.finished)
    }

    @Test
    fun whatThePlayerSavesGoesIntoHistoryHearingsAgainIncluded(): Unit = runBlocking {
        // Under 5 s: nothing worth keeping.
        progress.save(video, 3_000, 600_000)
        progress.save(video, 90_000, 600_000)
        until { it.singleOrNull()?.state?.positionMs == 90_000L }

        progress.save(genesis1, 299_000, 300_000)
        withTimeout(5_000) { runs.state.first { it.currentHeard.isNotEmpty() } }
        withTimeout(5_000) { progress.states.first { it[genesis1.id]?.finished == true } }
        until { it.size == 2 }
        history.clear()
        until { it.isEmpty() }
        // Heard again in the same run (the player saves on the way, then at the end): the run and the resume point don't change, but History has it.
        progress.save(genesis1, 120_000, 300_000)
        progress.save(genesis1, 299_000, 300_000)
        assertEquals(true, until { it.singleOrNull()?.state?.finished == true }.single().state.finished)
    }

    @Test
    fun savingTheSameSpotAgainLeavesHistoryAlone(): Unit = runBlocking {
        // A chapter heard in this run, started again: its progress row isn't updated, so only History's own memory knows the spot.
        progress.save(genesis1, 299_000, 300_000)
        withTimeout(5_000) { runs.state.first { it.currentHeard.isNotEmpty() } }
        withTimeout(5_000) { progress.states.first { it[genesis1.id]?.finished == true } }
        until { it.isNotEmpty() }
        history.clear()
        until { it.isEmpty() }
        progress.save(genesis1, 60_000, 300_000)
        val paused = until { it.singleOrNull()?.state?.positionMs == 60_000L }.single().state.updatedAt
        Thread.sleep(20)
        // A pause, then the app closing, saves the same spot again: History keeps the time it was really played.
        progress.save(genesis1, 60_000, 300_000)
        // Paused in the last seconds of a video, then closed: the same.
        progress.save(video, 590_000, 600_000)
        val ended = until { it.size == 2 }.first { it.video.id == video.id }.state.updatedAt
        Thread.sleep(20)
        progress.save(video, 590_000, 600_000)
        // Written after them (one queue): once this is in, the saves above were handled.
        val other = Video(naturalKey = "pub-o_E_1_VIDEO", title = "Other", duration = 100.0)
        progress.save(other, 50_000, 100_000)
        val entries = until { it.size == 3 }
        assertEquals(paused, entries.first { it.video.id == genesis1.id }.state.updatedAt)
        assertEquals(ended, entries.first { it.video.id == video.id }.state.updatedAt)
    }

    @Test
    fun clearingHistoryKeepsResumePointsAndRuns(): Unit = runBlocking {
        progress.save(video, 90_000, 600_000)
        progress.save(genesis1, 299_000, 300_000)
        until { it.size == 2 }
        withTimeout(5_000) { runs.state.first { it.currentHeard.isNotEmpty() } }
        withTimeout(5_000) { progress.states.first { it[video.id]?.positionMs == 90_000L } }
        history.clear()
        until { it.isEmpty() }
        assertEquals(90_000L, progress.resumePositionMs(video.id))
        assertEquals(setOf(RunKey.of(1, 1)), runs.state.value.currentHeard)

        // Holding a row takes out that day only; "Remove from History" takes the thing out of every day.
        history.record(video, 10_000, 600_000, finished = false, at = DEC_24_2026_10H)
        history.record(video, 20_000, 600_000, finished = false, at = DEC_25_2026_9H)
        history.record(genesis1, 20_000, 300_000, finished = false, at = DEC_25_2026_9H)
        val three = until { it.size == 3 }
        history.remove(three.first { it.video.id == video.id && it.day == 20261225 })
        assertEquals(setOf(video.id to 20261224, genesis1.id to 20261225), until { it.size == 2 }.map { it.video.id to it.day }.toSet())
        history.remove(video.id)
        assertEquals(listOf(genesis1.id), until { it.size == 1 }.map { it.video.id })
        // Still nothing else touched.
        assertEquals(90_000L, progress.resumePositionMs(video.id))
        assertEquals(setOf(RunKey.of(1, 1)), runs.state.value.currentHeard)
    }

    @Test
    fun clearingTheBibleHistoryKeepsVideosAndAudio(): Unit = runBlocking {
        history.record(video, 10_000, 600_000, finished = false, at = DEC_24_2026_10H)
        history.record(genesis1, 20_000, 300_000, finished = false, at = DEC_24_2026_11H)
        history.record(genesis1, 30_000, 300_000, finished = false, at = DEC_25_2026_9H)
        // A chapter saved before Bible ids had a language ("bible:1:2").
        history.record(Video(naturalKey = "${Video.BIBLE_PREFIX}1:2", title = "Genesis 2", duration = 300.0), 10_000, 300_000, finished = false, at = DEC_25_2026_9H)
        until { it.size == 4 }
        history.clearBible()
        assertEquals(listOf(video.id), until { it.size == 1 }.map { it.video.id })
    }

    @Test
    fun recentlyPlayedHasEachVideoOnceNewestFirstAndNoBible(): Unit = runBlocking {
        val song = Video(naturalKey = "pub-sjjm_E_1_AUDIO", title = "Song", duration = 200.0)
        history.record(video, 10_000, 600_000, finished = false, at = DEC_24_2026_10H)
        history.record(genesis1, 20_000, 300_000, finished = false, at = DEC_24_2026_11H)
        history.record(song, 20_000, 200_000, finished = false, at = DEC_24_2026_11H + 1)
        history.record(video, 30_000, 600_000, finished = false, at = DEC_25_2026_9H)
        // Once the last write is in: the video, watched again on the 25th, comes first.
        val recent = withTimeout(20_000) { history.recentVideos(10).first { it.size == 2 && it.first().id == video.id } }
        assertEquals(listOf(video.id, song.id), recent.map { it.id })
    }

    private companion object {
        const val DEC_24_2026_10H = 1798106400000L
        const val DEC_24_2026_11H = 1798110000000L
        const val DEC_25_2026_9H = 1798189200000L
        const val HOUR = 3_600_000L
        const val MINUTE = 60_000L
    }
}

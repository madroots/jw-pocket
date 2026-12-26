package app.jwpocket.core.data.db

import androidx.room.testing.MigrationTestHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import java.util.TimeZone
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Databases written by earlier versions open in this one with everything in
 * them: progress (heard Bible chapters, resume positions), favourites, reading runs.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class DatabaseMigrationTest {

    @get:Rule
    val helper = MigrationTestHelper(
        InstrumentationRegistry.getInstrumentation(),
        PocketDatabase::class.java,
        emptyList(),
        FrameworkSQLiteOpenHelperFactory(),
    )

    private val name = "migration-test.db"

    /** A database as version 1 (JW Pocket 1.0 to 1.19) left it. */
    private fun createVersion1(vararg extra: String) {
        helper.createDatabase(name, 1).apply {
            execSQL(
                "INSERT INTO progress VALUES ('bible:E:1:1', '{\"naturalKey\":\"bible:E:1:1\",\"title\":\"Genesis 1\"}', 0, 300000, 1, 1736000000000)"
            )
            execSQL(
                "INSERT INTO progress VALUES ('pub-x_E_1_VIDEO', '{\"naturalKey\":\"pub-x_E_1_VIDEO\",\"title\":\"A video\"}', 61000, 900000, 0, 1736100000000)"
            )
            execSQL("INSERT INTO favorites VALUES ('pub-y_E_2_VIDEO', '{\"naturalKey\":\"pub-y_E_2_VIDEO\",\"title\":\"Favourite\"}', 1736200000000)")
            extra.forEach(::execSQL)
            close()
        }
    }

    private fun progressRow(videoId: String, naturalKey: String, finished: Boolean, updatedAt: Long) =
        "INSERT INTO progress VALUES ('$videoId', '{\"naturalKey\":\"$naturalKey\",\"title\":\"x\"}', 0, 300000, ${if (finished) 1 else 0}, $updatedAt)"

    @Test
    fun version1DataSurvivesOpeningInThisVersion() = runBlocking {
        createVersion1()
        val db = PocketDatabase.builder(ApplicationProvider.getApplicationContext(), name).build()
        try {
            val progress = db.progress().observeAll().first().associateBy { it.videoId }
            assertEquals(2, progress.size)
            assertEquals(true, progress.getValue("bible:E:1:1").finished)
            assertEquals(61000L, progress.getValue("pub-x_E_1_VIDEO").positionMs)
            assertEquals(listOf("pub-y_E_2_VIDEO"), db.favorites().observeAll().first().map { it.videoId })
        } finally {
            db.close()
        }
    }

    @Test
    fun migration1To2KeepsProgressAndFavouritesAndMakesTheFirstRun() {
        createVersion1(
            // Genesis 1, heard in English on 4 Jan 2025 (above) and in Slovak on 2 Jan: once, Slovak, 2 Jan.
            progressRow("bible:V:1:1", "bible:V:1:1", true, JAN_2_2025),
            // Genesis 2 marked by hand: no time.
            progressRow("bible:E:1:2", "bible:E:1:2", true, 0),
            // Genesis 3 as 1.12.0 saved it, without the language in the key.
            progressRow("bible:1:3", "bible:S:1:3", true, FEB_1_2025),
            // Started, not finished: not heard.
            progressRow("bible:E:1:4", "bible:E:1:4", false, MAR_10_2025),
        )
        val db = helper.runMigrationsAndValidate(
            name, 2, true, Migration1To2(firstRunName = { "My first run" }, now = { NOW }, zone = { UTC }),
        )
        // Nothing in progress or favourites changed.
        db.query("SELECT COUNT(*) FROM progress").use { it.moveToFirst(); assertEquals(6, it.getInt(0)) }
        db.query("SELECT videoId FROM favorites").use { it.moveToFirst(); assertEquals("pub-y_E_2_VIDEO", it.getString(0)) }
        db.query("SELECT positionMs FROM progress WHERE videoId = 'pub-x_E_1_VIDEO'").use { it.moveToFirst(); assertEquals(61000L, it.getLong(0)) }
        // One run, named after the year of its oldest chapter, started then, current.
        db.query("SELECT id, name, color, startedAt, endedAt, showPrevious FROM reading_run").use {
            assertEquals(1, it.count)
            it.moveToFirst()
            assertEquals("2025", it.getString(1))
            assertEquals(app.jwpocket.core.data.RunColors.FIRST, it.getInt(2))
            assertEquals(JAN_2_2025, it.getLong(3))
            assertTrue(it.isNull(4))
            assertEquals(1, it.getInt(5))
        }
        val chapters = HashMap<Int, Pair<Long?, String>>()
        db.query("SELECT chapter, heardAt, language FROM run_chapter WHERE book = 1").use {
            while (it.moveToNext()) chapters[it.getInt(0)] = (if (it.isNull(1)) null else it.getLong(1)) to it.getString(2)
        }
        assertEquals(mapOf(1 to (JAN_2_2025 to "V"), 2 to (null to "E"), 3 to (FEB_1_2025 to "S")), chapters)
        db.close()
    }

    @Test
    fun theAppOpensAVersion1DatabaseWithItsRealConfiguration() = runBlocking {
        helper.createDatabase(name, 1).apply {
            execSQL(progressRow("bible:E:43:3", "bible:E:43:3", true, 0)) // marked by hand only
            execSQL("INSERT INTO favorites VALUES ('pub-y_E_2_VIDEO', '{}', 1)")
            close()
        }
        val db = PocketDatabase.builder(ApplicationProvider.getApplicationContext(), name).build()
        try {
            val run = db.runs().current()!!
            assertEquals("My first cycle", run.name) // no chapter has a date
            assertEquals(listOf(RunChapterEntity(run.id, 43, 3, null, "E")), db.runs().chapters(run.id))
            assertEquals(1, db.progress().observeAll().first().size)
            assertEquals(1, db.favorites().observeAll().first().size)
        } finally {
            db.close()
        }
    }

    /** A database as version 2 (reading runs) left it: progress, a favourite, one run with two chapters. */
    private fun createVersion2(vararg extra: String) {
        helper.createDatabase(name, 2).apply {
            // Genesis 1 heard to the end on 2 Jan 2025 (finished rows keep position 0).
            execSQL(progressRow("bible:E:1:1", "bible:E:1:1", true, JAN_2_2025))
            // A video stopped at 1:01 on 10 Mar 2025.
            execSQL(
                "INSERT INTO progress VALUES ('pub-x_E_1_VIDEO', '{\"naturalKey\":\"pub-x_E_1_VIDEO\",\"title\":\"A video\"}', 61000, 900000, 0, $MAR_10_2025)"
            )
            // Genesis 2 only marked by hand: never played, no time.
            execSQL(progressRow("bible:E:1:2", "bible:E:1:2", true, 0))
            // Genesis 3 as 1.12.0 saved it (no language in the key), heard on 1 Feb 2025.
            execSQL(progressRow("bible:1:3", "bible:S:1:3", true, FEB_1_2025))
            execSQL("INSERT INTO favorites VALUES ('pub-y_E_2_VIDEO', '{\"naturalKey\":\"pub-y_E_2_VIDEO\",\"title\":\"Favourite\"}', 1736200000000)")
            execSQL("INSERT INTO reading_run (id, name, color, startedAt, endedAt, showPrevious) VALUES (1, '2025', 2, $JAN_2_2025, NULL, 1)")
            execSQL("INSERT INTO run_chapter VALUES (1, 1, 1, $JAN_2_2025, 'E')")
            execSQL("INSERT INTO run_chapter VALUES (1, 1, 2, NULL, 'E')")
            extra.forEach(::execSQL)
            close()
        }
    }

    @Test
    fun migration2To3KeepsEverythingAndFillsHistoryFromWhatWasPlayed() {
        createVersion2()
        val db = helper.runMigrationsAndValidate(name, 3, true, Migration2To3(zone = { UTC }))
        // Nothing else changed.
        db.query("SELECT COUNT(*) FROM progress").use { it.moveToFirst(); assertEquals(4, it.getInt(0)) }
        db.query("SELECT positionMs FROM progress WHERE videoId = 'pub-x_E_1_VIDEO'").use { it.moveToFirst(); assertEquals(61000L, it.getLong(0)) }
        db.query("SELECT videoId FROM favorites").use { it.moveToFirst(); assertEquals("pub-y_E_2_VIDEO", it.getString(0)) }
        db.query("SELECT COUNT(*) FROM run_chapter WHERE runId = 1").use { it.moveToFirst(); assertEquals(2, it.getInt(0)) }
        db.query("SELECT name, endedAt FROM reading_run").use { it.moveToFirst(); assertEquals("2025", it.getString(0)); assertTrue(it.isNull(1)) }
        // History: what was played, on the day it was last played; nothing for the chapter only marked by hand.
        val rows = HashMap<String, List<Long>>()
        db.query("SELECT videoId, day, positionMs, durationMs, finished, updatedAt FROM history").use {
            while (it.moveToNext()) rows[it.getString(0)] = listOf(it.getLong(1), it.getLong(2), it.getLong(3), it.getLong(4), it.getLong(5))
        }
        assertEquals(
            mapOf(
                // Heard to the end: the whole chapter.
                "bible:E:1:1" to listOf(20250102L, 300000L, 300000L, 1L, JAN_2_2025),
                "pub-x_E_1_VIDEO" to listOf(20250310L, 61000L, 900000L, 0L, MAR_10_2025),
                // Under the chapter's own id, with its language.
                "bible:S:1:3" to listOf(20250201L, 300000L, 300000L, 1L, FEB_1_2025),
            ),
            rows,
        )
        db.close()
    }

    @Test
    fun theAppOpensAVersion2DatabaseWithItsRealConfiguration() = runBlocking {
        createVersion2()
        val db = PocketDatabase.builder(ApplicationProvider.getApplicationContext(), name).build()
        try {
            assertEquals(setOf("bible:E:1:1", "pub-x_E_1_VIDEO", "bible:S:1:3"), db.history().observeAll().first().map { it.videoId }.toSet())
            // Newest first.
            assertEquals("pub-x_E_1_VIDEO", db.history().observeAll().first().first().videoId)
            assertEquals(4, db.progress().observeAll().first().size)
            assertEquals(2, db.runs().chapters(db.runs().current()!!.id).size)
            assertEquals(1, db.favorites().observeAll().first().size)
        } finally {
            db.close()
        }
    }

    @Test
    fun migration2To3SkipsBrokenRowsKeepsTheNewestOfADayAndUsesTheLocalDay() {
        createVersion2(
            // Nothing readable: left out, the migration goes on.
            "INSERT INTO progress VALUES ('broken', 'not json', 0, 1000, 1, $MAR_10_2025)",
            // Genesis 3 again under its own key, 3 h after the 1.12.0 row on the same day, stopped at 2:00: the newer one wins.
            "INSERT INTO progress VALUES ('bible:S:1:3', '{\"naturalKey\":\"bible:S:1:3\",\"title\":\"x\"}', 120000, 300000, 0, ${FEB_1_2025 + 3 * HOUR})",
            // Started for 3 s (or set back to the start by "not heard"): the app wouldn't record it either.
            "INSERT INTO progress VALUES ('pub-w_E_1_VIDEO', '{\"naturalKey\":\"pub-w_E_1_VIDEO\",\"title\":\"Brief\"}', 3000, 600000, 0, $MAR_10_2025)",
            // 23:30 UTC on 9 Mar is already 10 Mar in Bratislava.
            "INSERT INTO progress VALUES ('pub-z_E_1_VIDEO', '{\"naturalKey\":\"pub-z_E_1_VIDEO\",\"title\":\"Late\"}', 30000, 600000, 0, ${MAR_10_2025 - HOUR / 2})",
        )
        val db = helper.runMigrationsAndValidate(name, 3, true, Migration2To3(zone = { BRATISLAVA }))
        val rows = HashMap<String, List<Long>>()
        db.query("SELECT videoId, day, positionMs, finished FROM history").use {
            while (it.moveToNext()) rows[it.getString(0)] = listOf(it.getLong(1), it.getLong(2), it.getLong(3))
        }
        assertEquals(setOf("bible:E:1:1", "pub-x_E_1_VIDEO", "bible:S:1:3", "pub-z_E_1_VIDEO"), rows.keys)
        assertEquals(listOf(20250201L, 120000L, 0L), rows["bible:S:1:3"])
        assertEquals(20250310L, rows.getValue("pub-z_E_1_VIDEO")[0])
        // The progress table keeps every row, the broken one too.
        db.query("SELECT COUNT(*) FROM progress").use { it.moveToFirst(); assertEquals(8, it.getInt(0)) }
        db.close()
    }

    @Test
    fun migration2To3WithNothingPlayedMakesAnEmptyHistory() {
        createVersion2("DELETE FROM progress")
        val db = helper.runMigrationsAndValidate(name, 3, true, Migration2To3(zone = { UTC }))
        db.query("SELECT COUNT(*) FROM history").use { it.moveToFirst(); assertEquals(0, it.getInt(0)) }
        db.query("SELECT COUNT(*) FROM run_chapter").use { it.moveToFirst(); assertEquals(2, it.getInt(0)) }
        db.close()
    }

    @Test
    fun aVersion1DatabaseGoesThroughEveryVersion() {
        createVersion1()
        val db = helper.runMigrationsAndValidate(
            name, 3, true, Migration1To2(firstRunName = { "My first run" }, now = { NOW }, zone = { UTC }), Migration2To3(zone = { UTC }),
        )
        db.query("SELECT COUNT(*) FROM run_chapter").use { it.moveToFirst(); assertEquals(1, it.getInt(0)) }
        db.query("SELECT COUNT(*) FROM progress").use { it.moveToFirst(); assertEquals(2, it.getInt(0)) }
        val rows = HashMap<String, List<Long>>()
        db.query("SELECT videoId, day, positionMs, durationMs, finished FROM history").use {
            while (it.moveToNext()) rows[it.getString(0)] = listOf(it.getLong(1), it.getLong(2), it.getLong(3), it.getLong(4))
        }
        assertEquals(
            mapOf(
                "bible:E:1:1" to listOf(20250104L, 300000L, 300000L, 1L),
                "pub-x_E_1_VIDEO" to listOf(20250105L, 61000L, 900000L, 0L),
            ),
            rows,
        )
        db.close()
    }

    @Test
    fun noBibleChapterHeardNoRunYet() = runBlocking {
        createVersion1("UPDATE progress SET finished = 0")
        val db = PocketDatabase.builder(ApplicationProvider.getApplicationContext(), name).build()
        try {
            assertNull(db.runs().current())
            assertEquals(2, db.progress().observeAll().first().size)
        } finally {
            db.close()
        }
    }

    private companion object {
        val UTC: TimeZone = TimeZone.getTimeZone("UTC")
        val BRATISLAVA: TimeZone = TimeZone.getTimeZone("Europe/Bratislava")
        const val HOUR = 3_600_000L
        const val JAN_2_2025 = 1735776000000L
        const val FEB_1_2025 = 1738368000000L
        const val MAR_10_2025 = 1741564800000L
        const val NOW = 1766448000000L
    }
}

package app.jwpocket.core.data.db

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import app.jwpocket.core.data.HistoryDay
import app.jwpocket.core.data.RunColors
import app.jwpocket.core.data.RunSeed
import app.jwpocket.core.data.toVideo
import java.util.TimeZone

/**
 * Version 2: reading runs. The tables are added, and the Bible chapters heard so far
 * become the first run, so nobody loses a chapter. The progress table is not touched.
 *
 * @param firstRunName the run's name when no heard chapter has a date ("My first cycle").
 */
internal class Migration1To2(
    private val firstRunName: () -> String,
    private val now: () -> Long = System::currentTimeMillis,
    private val zone: () -> TimeZone = TimeZone::getDefault,
) : Migration(1, 2) {

    override fun migrate(db: SupportSQLiteDatabase) {
        // As in schemas/…/2.json.
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS `reading_run` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `name` TEXT NOT NULL, " +
                "`color` INTEGER NOT NULL, `startedAt` INTEGER NOT NULL, `endedAt` INTEGER, `showPrevious` INTEGER NOT NULL)"
        )
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS `run_chapter` (`runId` INTEGER NOT NULL, `book` INTEGER NOT NULL, `chapter` INTEGER NOT NULL, " +
                "`heardAt` INTEGER, `language` TEXT NOT NULL, PRIMARY KEY(`runId`, `book`, `chapter`))"
        )

        val rows = ArrayList<RunSeed.Row>()
        db.query("SELECT videoId, videoJson, updatedAt FROM progress WHERE finished = 1 AND videoId LIKE 'bible:%'").use { c ->
            while (c.moveToNext()) rows += RunSeed.Row(c.getString(0), c.getString(1), c.getLong(2))
        }
        val marks = RunSeed.marks(rows)
        if (marks.isEmpty()) return // The first run starts with the first chapter heard.

        val run = ContentValues().apply {
            put("name", RunSeed.name(marks, zone(), firstRunName()))
            put("color", RunColors.FIRST)
            put("startedAt", RunSeed.startedAt(marks, now()))
            putNull("endedAt")
            put("showPrevious", 1)
        }
        val runId = db.insert("reading_run", SQLiteDatabase.CONFLICT_ABORT, run)
        db.compileStatement("INSERT INTO run_chapter (runId, book, chapter, heardAt, language) VALUES (?, ?, ?, ?, ?)").use { insert ->
            marks.forEach { mark ->
                insert.clearBindings()
                insert.bindLong(1, runId)
                insert.bindLong(2, mark.book.toLong())
                insert.bindLong(3, mark.chapter.toLong())
                if (mark.heardAt != null) insert.bindLong(4, mark.heardAt) else insert.bindNull(4)
                insert.bindString(5, mark.language)
                insert.executeInsert()
            }
        }
    }
}

/**
 * Version 3: History (everything played, by day, kept). The table is added and filled
 * from the progress saved so far: everything played once has an entry on the day it
 * was last played. Chapters only marked by hand (never played, no time) aren't in it.
 * Something played partly and then marked by hand kept the time it was played and
 * shows as played to the end that day: version 2 can't tell it from a real ending
 * (RunSeed takes the same view). The other tables are not touched.
 */
internal class Migration2To3(private val zone: () -> TimeZone = TimeZone::getDefault) : Migration(2, 3) {

    override fun migrate(db: SupportSQLiteDatabase) {
        // As in schemas/…/3.json.
        db.execSQL(
            "CREATE TABLE IF NOT EXISTS `history` (`videoId` TEXT NOT NULL, `day` INTEGER NOT NULL, `videoJson` TEXT NOT NULL, " +
                "`positionMs` INTEGER NOT NULL, `durationMs` INTEGER NOT NULL, `finished` INTEGER NOT NULL, `updatedAt` INTEGER NOT NULL, " +
                "PRIMARY KEY(`videoId`, `day`))"
        )
        db.execSQL("CREATE INDEX IF NOT EXISTS `index_history_updatedAt` ON `history` (`updatedAt`)")

        val tz = zone()
        db.compileStatement(
            "INSERT OR REPLACE INTO history (videoId, day, videoJson, positionMs, durationMs, finished, updatedAt) VALUES (?, ?, ?, ?, ?, ?, ?)"
        ).use { insert ->
            // As the app records: played to the end, or past the first 5 s.
            db.query(
                "SELECT videoJson, positionMs, durationMs, finished, updatedAt FROM progress " +
                    "WHERE updatedAt > 0 AND (finished = 1 OR positionMs >= 5000) ORDER BY updatedAt"
            ).use { c ->
                while (c.moveToNext()) {
                    // By the video's own id: rows 1.12.0 saved under a language-free Bible key belong to their language.
                    val json = c.getString(0)
                    val video = json.toVideo() ?: continue
                    val finished = c.getInt(3) != 0
                    val duration = c.getLong(2)
                    val at = c.getLong(4)
                    insert.clearBindings()
                    insert.bindString(1, video.id)
                    insert.bindLong(2, HistoryDay.of(at, tz).toLong())
                    insert.bindString(3, json)
                    insert.bindLong(4, if (finished) duration else c.getLong(1))
                    insert.bindLong(5, duration)
                    insert.bindLong(6, if (finished) 1 else 0)
                    insert.bindLong(7, at)
                    insert.executeInsert()
                }
            }
        }
    }
}

package app.jwpocket.core.data.db

import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase
import app.jwpocket.core.data.RunColors
import app.jwpocket.core.data.RunSeed
import java.util.TimeZone

/**
 * Version 2: reading runs. The tables are added, and the Bible chapters heard so far
 * become the first run, so nobody loses a chapter. The progress table is not touched.
 *
 * @param firstRunName the run's name when no heard chapter has a date ("My first run").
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
        db.query("SELECT videoId, videoJson, updatedAt, durationMs FROM progress WHERE finished = 1 AND videoId LIKE 'bible:%'").use { c ->
            while (c.moveToNext()) rows += RunSeed.Row(c.getString(0), c.getString(1), c.getLong(2), c.getLong(3))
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

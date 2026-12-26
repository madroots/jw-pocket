package app.jwpocket.core.data.db

import androidx.room.Dao
import androidx.room.Embedded
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Update
import kotlinx.coroutines.flow.Flow

/**
 * One reading run through the Bible. The run with no [endedAt] is the current one.
 * [color] is an index into RunColors (JW Library's six highlight colours).
 * [showPrevious]: no longer used (the faint stripe of the run before was dropped); the
 * column stays so version 2 databases keep their schema. New runs save false.
 */
@Entity(tableName = "reading_run")
data class RunEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val name: String,
    val color: Int,
    val startedAt: Long,
    val endedAt: Long?,
    val showPrevious: Boolean,
)

/**
 * A chapter heard in a run, once whatever the language: the first [language] it was
 * heard in and when ([heardAt]; null = marked as heard by hand, no date).
 */
@Entity(tableName = "run_chapter", primaryKeys = ["runId", "book", "chapter"])
data class RunChapterEntity(
    val runId: Long,
    val book: Int,
    val chapter: Int,
    val heardAt: Long?,
    val language: String,
)

/** A run with one of its chapters (null columns: a run without chapters), from one query so both tables are read together. */
data class RunWithChapter(
    @Embedded val run: RunEntity,
    val book: Int?,
    val chapter: Int?,
    val heardAt: Long?,
    val language: String?,
)

@Dao
interface RunDao {
    /** Every run and its chapters in one consistent read (two separate flows can briefly disagree). */
    @Query(
        "SELECT reading_run.*, run_chapter.book, run_chapter.chapter, run_chapter.heardAt, run_chapter.language " +
            "FROM reading_run LEFT JOIN run_chapter ON run_chapter.runId = reading_run.id"
    )
    fun observeAll(): Flow<List<RunWithChapter>>

    @Query("SELECT * FROM reading_run WHERE endedAt IS NULL ORDER BY startedAt DESC, id DESC LIMIT 1")
    suspend fun current(): RunEntity?

    @Query("SELECT * FROM reading_run WHERE id = :id")
    suspend fun run(id: Long): RunEntity?

    @Query("SELECT * FROM reading_run")
    suspend fun runs(): List<RunEntity>

    @Query("SELECT name FROM reading_run")
    suspend fun names(): List<String>

    @Insert
    suspend fun insertRun(run: RunEntity): Long

    @Update
    suspend fun updateRun(run: RunEntity)

    @Query("DELETE FROM reading_run WHERE id = :id")
    suspend fun deleteRun(id: Long)

    @Query("SELECT * FROM run_chapter WHERE runId = :runId AND book = :book AND chapter = :chapter")
    suspend fun chapter(runId: Long, book: Int, chapter: Int): RunChapterEntity?

    @Query("SELECT * FROM run_chapter WHERE runId = :runId")
    suspend fun chapters(runId: Long): List<RunChapterEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun putChapters(rows: List<RunChapterEntity>)

    @Query("DELETE FROM run_chapter WHERE runId = :runId AND book = :book AND chapter = :chapter")
    suspend fun deleteChapter(runId: Long, book: Int, chapter: Int)

    @Query("DELETE FROM run_chapter WHERE runId = :runId")
    suspend fun deleteChapters(runId: Long)

    /** Copies run [from]'s chapters into run [to], keeping what [to] already has. */
    @Query(
        "INSERT OR IGNORE INTO run_chapter (runId, book, chapter, heardAt, language) " +
            "SELECT :to, book, chapter, heardAt, language FROM run_chapter WHERE runId = :from"
    )
    suspend fun moveChapters(from: Long, to: Long)

    /** Chapters marked by hand in run [to] take the date (and language) they were heard with in run [from]. */
    @Query(
        "UPDATE run_chapter SET " +
            "language = (SELECT n.language FROM run_chapter n WHERE n.runId = :from AND n.book = run_chapter.book AND n.chapter = run_chapter.chapter), " +
            "heardAt = (SELECT n.heardAt FROM run_chapter n WHERE n.runId = :from AND n.book = run_chapter.book AND n.chapter = run_chapter.chapter) " +
            "WHERE runId = :to AND heardAt IS NULL AND EXISTS (SELECT 1 FROM run_chapter n WHERE n.runId = :from AND n.book = run_chapter.book " +
            "AND n.chapter = run_chapter.chapter AND n.heardAt IS NOT NULL)"
    )
    suspend fun dateHandMarks(from: Long, to: Long)
}

package app.jwpocket.core.data.db

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import kotlinx.coroutines.flow.Flow

/**
 * One thing played on one day (Bible chapter, video, song, drama): where it stopped that
 * day, or that it was played to the end. [day] is the local date as yyyyMMdd. Kept until
 * the person clears History; unlike [ProgressEntity] (one row per video, the latest
 * position) every day keeps its own row.
 */
@Entity(tableName = "history", primaryKeys = ["videoId", "day"], indices = [Index("updatedAt")])
data class HistoryEntity(
    val videoId: String,
    val day: Int,
    val videoJson: String,
    val positionMs: Long,
    val durationMs: Long,
    val finished: Boolean,
    val updatedAt: Long,
)

@Dao
interface HistoryDao {
    @Query("SELECT * FROM history ORDER BY updatedAt DESC")
    fun observeAll(): Flow<List<HistoryEntity>>

    @Query("SELECT * FROM history WHERE videoId = :videoId AND day = :day")
    suspend fun get(videoId: String, day: Int): HistoryEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(entity: HistoryEntity)

    /** Videos and audio (no Bible chapters), each once at its latest entry, newest first: Library's Recently played. */
    @Query(
        "SELECT * FROM history AS h WHERE videoId NOT LIKE 'bible:%' " +
            "AND updatedAt = (SELECT MAX(updatedAt) FROM history WHERE videoId = h.videoId) ORDER BY updatedAt DESC LIMIT :limit"
    )
    fun observeRecentVideos(limit: Int): Flow<List<HistoryEntity>>

    @Query("DELETE FROM history WHERE videoId = :videoId")
    suspend fun deleteVideo(videoId: String)

    @Query("DELETE FROM history WHERE videoId = :videoId AND day = :day")
    suspend fun deleteEntry(videoId: String, day: Int)

    @Query("DELETE FROM history")
    suspend fun clear()

    /** Bible chapters only (History opened from the Bible tab); videos and audio stay. */
    @Query("DELETE FROM history WHERE videoId LIKE 'bible:%'")
    suspend fun clearBible()
}

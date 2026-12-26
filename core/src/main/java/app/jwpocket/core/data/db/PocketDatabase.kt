package app.jwpocket.core.data.db

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import app.jwpocket.core.R
import app.jwpocket.core.util.withAppLanguage
import kotlinx.coroutines.flow.Flow

/** Where the person is in a video. Finished videos stay, for Recently played and "Watched" marks. */
@Entity(tableName = "progress")
data class ProgressEntity(
    @PrimaryKey val videoId: String,
    val videoJson: String,
    val positionMs: Long,
    val durationMs: Long,
    val finished: Boolean,
    val updatedAt: Long,
)

@Entity(tableName = "favorites")
data class FavoriteEntity(
    @PrimaryKey val videoId: String,
    val videoJson: String,
    val addedAt: Long,
)

@Dao
interface ProgressDao {
    @Query("SELECT * FROM progress ORDER BY updatedAt DESC")
    fun observeAll(): Flow<List<ProgressEntity>>

    @Query("SELECT * FROM progress WHERE videoId = :videoId")
    suspend fun get(videoId: String): ProgressEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(entity: ProgressEntity)

    @Query("DELETE FROM progress WHERE videoId = :videoId")
    suspend fun delete(videoId: String)
}

@Dao
interface FavoriteDao {
    @Query("SELECT * FROM favorites ORDER BY addedAt DESC")
    fun observeAll(): Flow<List<FavoriteEntity>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insert(entity: FavoriteEntity)

    @Query("DELETE FROM favorites WHERE videoId = :videoId")
    suspend fun delete(videoId: String)

    @Query("SELECT EXISTS(SELECT 1 FROM favorites WHERE videoId = :videoId)")
    suspend fun exists(videoId: String): Boolean
}

/**
 * Progress, favourites, reading runs and History. Each version's schema is exported to core/schemas and committed;
 * a new version needs a real migration (tested in DatabaseMigrationTest): an update must
 * never cost anyone their progress, so there is no destructive fallback.
 */
@Database(
    entities = [ProgressEntity::class, FavoriteEntity::class, RunEntity::class, RunChapterEntity::class, HistoryEntity::class],
    version = 3,
    exportSchema = true,
)
abstract class PocketDatabase : RoomDatabase() {
    abstract fun progress(): ProgressDao
    abstract fun favorites(): FavoriteDao
    abstract fun runs(): RunDao
    abstract fun history(): HistoryDao

    companion object {
        const val NAME = "jw_pocket.db"

        fun create(context: Context): PocketDatabase = builder(context, NAME).build()

        /** The app's configuration: every migration, nothing dropped. Tests open their databases with it too. */
        internal fun builder(context: Context, name: String): RoomDatabase.Builder<PocketDatabase> {
            val app = context.applicationContext
            return Room.databaseBuilder(app, PocketDatabase::class.java, name)
                .addMigrations(Migration1To2(firstRunName = { app.withAppLanguage().getString(R.string.runs_first_run) }), Migration2To3())
        }
    }
}

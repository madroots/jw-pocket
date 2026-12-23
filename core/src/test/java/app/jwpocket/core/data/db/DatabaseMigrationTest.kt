package app.jwpocket.core.data.db

import androidx.room.testing.MigrationTestHelper
import androidx.sqlite.db.framework.FrameworkSQLiteOpenHelperFactory
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Databases written by released versions open in this one with everything in
 * them: progress (heard Bible chapters, resume positions) and favourites.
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
    private fun createVersion1() {
        helper.createDatabase(name, 1).apply {
            execSQL(
                "INSERT INTO progress VALUES ('bible:E:1:1', '{\"naturalKey\":\"bible:E:1:1\",\"title\":\"Genesis 1\"}', 0, 300000, 1, 1736000000000)"
            )
            execSQL(
                "INSERT INTO progress VALUES ('pub-x_E_1_VIDEO', '{\"naturalKey\":\"pub-x_E_1_VIDEO\",\"title\":\"A video\"}', 61000, 900000, 0, 1736100000000)"
            )
            execSQL("INSERT INTO favorites VALUES ('pub-y_E_2_VIDEO', '{\"naturalKey\":\"pub-y_E_2_VIDEO\",\"title\":\"Favourite\"}', 1736200000000)")
            close()
        }
    }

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
}

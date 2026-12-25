package app.jwpocket.core.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Bible language picked from the Bible tab's chip, and the recently read ones it remembers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SettingsRepositoryTest {

    private val context: Context = ApplicationProvider.getApplicationContext()

    @Before
    fun clean() {
        context.getSharedPreferences(SettingsRepository.PREFS, Context.MODE_PRIVATE).edit().clear().commit()
    }

    @Test
    fun recentBibleLanguagesAreNewestFirstOnceEachAndAtMostFour() {
        val settings = SettingsRepository(context)
        // Following the video language (English) until a language is picked.
        settings.setBibleLanguage("V")
        assertEquals("V", settings.current.bibleLanguageCode)
        assertEquals(listOf("E"), settings.current.bibleRecent)
        settings.setBibleLanguage("S")
        settings.setBibleLanguage("E")
        // English is read now, so it isn't "recent"; Slovak and Spanish are, newest first.
        assertEquals(listOf("S", "V"), settings.current.bibleRecent)
        listOf("X", "F", "G", "B").forEach(settings::setBibleLanguage)
        assertEquals(listOf("G", "F", "X", "E"), settings.current.bibleRecent)
        // Picking the language already read changes nothing.
        settings.setBibleLanguage("B")
        assertEquals(listOf("G", "F", "X", "E"), settings.current.bibleRecent)

        // Kept across starts.
        val again = SettingsRepository(context).current
        assertEquals("B", again.bibleLanguage)
        assertEquals(listOf("G", "F", "X", "E"), again.bibleRecent)
    }
}

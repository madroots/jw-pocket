package app.jwpocket.core.data

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Bible language picked from the Bible tab's chip, counted with the other language picks; "What's new" cards seen. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class SettingsRepositoryTest {

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val prefs get() = context.getSharedPreferences(SettingsRepository.PREFS, Context.MODE_PRIVATE)

    @Before
    fun clean() {
        prefs.edit().clear().commit()
    }

    @Test
    fun bibleLanguagePicksCountWithTheOtherLanguagesMostUsedFirst() {
        val settings = SettingsRepository(context)
        // Following the video language (English) until a language is picked.
        settings.setBibleLanguage("V")
        assertEquals("V", settings.current.bibleLanguageCode)
        assertEquals(listOf("V"), settings.current.languagesByUse)
        // Back and forth between Spanish and English (the video language, never counted, like in the player), once German.
        listOf("S", "E", "S", "E", "S", "X").forEach(settings::setBibleLanguage)
        assertEquals("X", settings.current.bibleLanguage)
        assertEquals(listOf("S", "X", "V"), settings.current.languagesByUse)
        // The Bible's picks and the subtitles' are the same counts: the subtitle lists pin the same two.
        assertEquals(listOf("S", "X"), settings.current.pinnedLanguages)
        settings.setSubtitleLanguage("X")
        settings.setSubtitleLanguage("X")
        assertEquals(listOf("X", "S", "V"), settings.current.languagesByUse)

        // Kept across starts.
        val again = SettingsRepository(context).current
        assertEquals("X", again.bibleLanguage)
        assertEquals(listOf("X", "S", "V"), again.languagesByUse)
    }

    @Test
    fun recentBibleLanguagesOfTestBuildsCountOnceAfterTheOthers() {
        prefs.edit().putString("language_uses", "F:2").putString("bible_recent", "S,F,V").putString("bible_language", "E").commit()
        val settings = SettingsRepository(context)
        assertEquals(listOf(LanguageUse("F", 2), LanguageUse("S", 1), LanguageUse("V", 1)), settings.current.languageUses)
        // Saved the new way; the old key goes.
        settings.setBibleLanguage("S")
        assertEquals("S:2,F:2,V:1", prefs.getString("language_uses", null))
        assertTrue(!prefs.contains("bible_recent"))

        // Saved before 1.11 (recent subtitles only) and by a test build: both count once, subtitles first; the video language (English) doesn't.
        prefs.edit().clear().putString("subtitle_recent", "F,D").putString("bible_recent", "S,E,F").commit()
        assertEquals(listOf(LanguageUse("F", 1), LanguageUse("D", 1), LanguageUse("S", 1)), SettingsRepository(context).current.languageUses)
    }

    @Test
    fun whatsNewCardsAreSeenOnceForGoodAndAFreshInstallStaysFresh() {
        val settings = SettingsRepository(context)
        assertTrue(settings.firstRun)
        assertTrue(settings.current.featuresSeen.isEmpty())
        settings.markFeaturesSeen(listOf("runs"))
        settings.markFeaturesSeen(listOf("runs", "next"))
        val again = SettingsRepository(context)
        assertEquals(setOf("runs", "next"), again.current.featuresSeen)
        // Only the cards were saved: the first start (matching the video language to the phone) isn't over.
        assertTrue(again.firstRun)
    }
}

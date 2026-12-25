package app.jwpocket.core.data

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/** Every choice the person makes in Settings (and a few made in the player). */
data class Settings(
    /** Language of the app's own text, a tag from AppLanguage; null = the device's language. */
    val appLanguage: String? = null,
    /** Library (video) language, JW code ("E" = English). */
    val languageCode: String = ENGLISH,
    val languageName: String = "English",
    /** Streaming quality; null = Auto. */
    val streamQuality: String? = null,
    /** Download quality; null = ask every time. */
    val downloadQuality: String? = null,
    val wifiOnlyDownloads: Boolean = false,
    /** Default subtitles: null = follow the video language, [SUBTITLES_OFF], or a language picked (kept even if the videos later use it too). */
    val subtitleLanguage: String? = null,
    /**
     * Languages picked (subtitles, a video's language in the player, the Bible's language) and how
     * often, most recent first. Every language list puts the most used ones on top.
     */
    val languageUses: List<LanguageUse> = emptyList(),
    /** Language of the Bible tab and its reading; null = follow the video language, else a language picked (kept). */
    val bibleLanguage: String? = null,
    val subtitleScale: Float = 1f,
    /** Keep playing (as audio) when the app goes to the background or the screen locks. */
    val backgroundPlayback: Boolean = true,
    /** Shrink to a floating window when leaving the app during a video. */
    val autoPictureInPicture: Boolean = true,
    /** Play the next video of the row when one ends. */
    val autoplayNext: Boolean = true,
    /** Phone: notify when a new monthly JW Broadcasting program appears. */
    val notifyBroadcasting: Boolean = true,
    /** Phone: notify when a new Governing Body update (or other news video) appears. */
    val notifyNews: Boolean = true,
    /** When only the sound plays (background, the car), stream the smallest quality. */
    val listenSaver: ListenSaver = ListenSaver.MobileData,
    /** Phone colour theme ("charcoal", "navy", "tweed", "oxford", "linen"); null = not picked yet (the app asks once). */
    val theme: String? = null,
    /** The year whose "Start a new run?" card was answered (January, Bible tab); 0 = none. */
    val runOfferYear: Int = 0,
    /** The run whose "Whole Bible heard" card was put away; 0 = none. */
    val runCompleteSeen: Long = 0,
    /** Phone: the "What's new" cards already shown (their keys). */
    val featuresSeen: Set<String> = emptySet(),
) {
    /** Every language picked, the most used first (the more recent first on a tie). */
    val languagesByUse: List<String>
        get() = languageUses.withIndex().sortedWith(compareByDescending<IndexedValue<LanguageUse>> { it.value.count }.thenBy { it.index })
            .map { it.value.code }

    /** The two languages picked most, always at the top of language lists; English until two are used. */
    val pinnedLanguages: List<String> get() = (languagesByUse + ENGLISH).distinct().take(2)

    /** Of [pinnedLanguages], those really picked before (labelled "most used" in lists). */
    val mostUsedLanguages: List<String> get() = pinnedLanguages.filter { code -> languageUses.any { it.code == code } }

    /** The language the Bible is read in. */
    val bibleLanguageCode: String get() = bibleLanguage ?: languageCode

    companion object {
        const val ENGLISH = "E"
        const val SUBTITLES_OFF = "off"
    }
}

/** A language picked [count] times. */
data class LanguageUse(val code: String, val count: Int)

/** When to stream the smallest quality while only the sound is heard. */
enum class ListenSaver {
    Off,
    /** Only on metered connections (mobile data, hotspots). */
    MobileData,
    Always;

    fun applies(metered: Boolean): Boolean = this == Always || (this == MobileData && metered)
}

class SettingsRepository(context: Context) {

    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Nothing saved yet: the first start after installing. */
    val firstRun: Boolean = !prefs.contains("language_code")

    private val _settings = MutableStateFlow(read())
    val settings: StateFlow<Settings> = _settings.asStateFlow()
    val current: Settings get() = _settings.value

    /** Synchronized with [markFeaturesSeen]: the first start's language match saves from another thread. */
    @Synchronized
    fun update(transform: (Settings) -> Settings) {
        _settings.update(transform)
        write(_settings.value)
    }

    /**
     * The default language of videos and audio. Subtitles and the Bible that
     * follow it change with it; a language picked for them stays.
     */
    fun setLanguage(code: String, name: String) = update { it.copy(languageCode = code, languageName = name) }

    /**
     * The Bible is read in [code] from now on. The pick counts in [Settings.languageUses] like a
     * language picked in the player: the video language doesn't count (lists offer it anyway).
     */
    fun setBibleLanguage(code: String) = update { it.copy(bibleLanguage = code, languageUses = withPick(it, code)) }

    /** Default subtitles: null = follow the video language, [Settings.SUBTITLES_OFF], or a language. */
    fun setSubtitleLanguage(choice: String?) = update {
        val uses = if (choice != null && choice != Settings.SUBTITLES_OFF) withUse(it, choice) else it.languageUses
        it.copy(subtitleLanguage = choice, languageUses = uses)
    }

    /** A language picked for one video in the player: counts toward the languages pinned at the top, like subtitle picks. */
    fun recordLanguageUse(code: String) = update { it.copy(languageUses = withPick(it, code)) }

    /**
     * "What's new" cards: [keys] were shown (or are old news), never again. Keys are saved comma-joined.
     * Saves only this, so a fresh install's first start can call it without saving the rest (see [firstRun]).
     */
    @Synchronized
    fun markFeaturesSeen(keys: Collection<String>) {
        require(keys.none { ',' in it }) { "A feature key can't hold a comma: $keys" }
        _settings.update { it.copy(featuresSeen = it.featuresSeen + keys) }
        prefs.edit().putString(KEY_FEATURES_SEEN, _settings.value.featuresSeen.sorted().joinToString(",")).apply()
    }

    /** A language picked for something (a video, the Bible): counted, unless it's the video language anyway. */
    private fun withPick(s: Settings, code: String): List<LanguageUse> = if (code == s.languageCode) s.languageUses else withUse(s, code)

    private fun withUse(s: Settings, code: String): List<LanguageUse> {
        val count = s.languageUses.firstOrNull { it.code == code }?.count ?: 0
        return (listOf(LanguageUse(code, count + 1)) + s.languageUses.filter { it.code != code }).take(MAX_USES)
    }

    /** [tag] from AppLanguage, or null to follow the device. Screens must be recreated to show it. */
    fun setAppLanguage(tag: String?) = update { it.copy(appLanguage = tag) }

    private fun read() = Settings(
        appLanguage = prefs.getString(KEY_APP_LANGUAGE, null),
        languageCode = prefs.getString("language_code", null) ?: Settings.ENGLISH,
        languageName = prefs.getString("language_name", null) ?: "English",
        streamQuality = prefs.getString("stream_quality", null),
        downloadQuality = prefs.getString("download_quality", null),
        wifiOnlyDownloads = prefs.getBoolean("wifi_only_downloads", false),
        subtitleLanguage = prefs.getString("subtitle_language", null),
        languageUses = readUses(),
        bibleLanguage = prefs.getString("bible_language", null),
        subtitleScale = prefs.getFloat("subtitle_scale", 1f),
        backgroundPlayback = prefs.getBoolean("background_playback", true),
        autoPictureInPicture = prefs.getBoolean("auto_pip", true),
        autoplayNext = prefs.getBoolean("autoplay_next", true),
        notifyBroadcasting = prefs.getBoolean("notify_broadcasting", true),
        notifyNews = prefs.getBoolean("notify_news", true),
        listenSaver = prefs.getString("listen_saver", null)?.let { name -> ListenSaver.entries.firstOrNull { it.name == name } } ?: ListenSaver.MobileData,
        theme = prefs.getString("theme", null),
        runOfferYear = prefs.getInt("run_offer_year", 0),
        runCompleteSeen = prefs.getLong("run_complete_seen", 0),
        featuresSeen = prefs.getString(KEY_FEATURES_SEEN, null).orEmpty().split(',').filter { it.isNotBlank() }.toSet(),
    )

    private fun write(s: Settings) {
        prefs.edit()
            .putString(KEY_APP_LANGUAGE, s.appLanguage)
            .putString("language_code", s.languageCode)
            .putString("language_name", s.languageName)
            .putString("stream_quality", s.streamQuality)
            .putString("download_quality", s.downloadQuality)
            .putBoolean("wifi_only_downloads", s.wifiOnlyDownloads)
            .putString("subtitle_language", s.subtitleLanguage)
            .putString("language_uses", s.languageUses.joinToString(",") { "${it.code}:${it.count}" })
            .remove("subtitle_recent")
            .putString("bible_language", s.bibleLanguage)
            .remove("bible_recent")
            .putFloat("subtitle_scale", s.subtitleScale)
            .putBoolean("background_playback", s.backgroundPlayback)
            .putBoolean("auto_pip", s.autoPictureInPicture)
            .putBoolean("autoplay_next", s.autoplayNext)
            .putBoolean("notify_broadcasting", s.notifyBroadcasting)
            .putBoolean("notify_news", s.notifyNews)
            .putString("listen_saver", s.listenSaver.name)
            .putString("theme", s.theme)
            .putInt("run_offer_year", s.runOfferYear)
            .putLong("run_complete_seen", s.runCompleteSeen)
            .putString(KEY_FEATURES_SEEN, s.featuresSeen.sorted().joinToString(","))
            .apply()
    }

    /**
     * "S:3,F:1"; before 1.11 only the recent codes were kept ("S,F"), each counted once. Test builds
     * of the Bible tab kept recent Bible languages apart ("bible_recent"): they count once each, after the others
     * (not the video language, which never counts).
     */
    private fun readUses(): List<LanguageUse> {
        val uses = prefs.getString("language_uses", null)?.split(',')?.mapNotNull { entry ->
            val code = entry.substringBefore(':')
            val count = entry.substringAfter(':', "").toIntOrNull() ?: return@mapNotNull null
            LanguageUse(code, count).takeIf { code.isNotBlank() }
        } ?: prefs.getString("subtitle_recent", "").orEmpty().split(',').filter { it.isNotBlank() }.map { LanguageUse(it, 1) }
        val videoLanguage = prefs.getString("language_code", null) ?: Settings.ENGLISH
        val bible = prefs.getString("bible_recent", null).orEmpty().split(',')
            .filter { code -> code.isNotBlank() && code != videoLanguage && uses.none { it.code == code } }
        return (uses + bible.distinct().map { LanguageUse(it, 1) }).take(MAX_USES)
    }

    companion object {
        const val PREFS = "jw_pocket_settings"
        const val KEY_APP_LANGUAGE = "app_language"
        private const val KEY_FEATURES_SEEN = "features_seen"
        /** Languages remembered for the counts; enough that a once-a-year pick doesn't push out a favorite. */
        private const val MAX_USES = 12
    }
}

import Foundation
import Observation

/// A language picked [count] times.
struct LanguageUse: Codable, Hashable { let code: String; let count: Int }

/// When to stream the smallest quality while only the sound is heard.
enum ListenSaver: String, Codable, CaseIterable {
    case off = "Off", mobileData = "MobileData", always = "Always"
    func applies(metered: Bool) -> Bool { self == .always || (self == .mobileData && metered) }
}

/// Every choice the person makes in Settings (and a few made in the player). Same fields
/// and defaults as the Android app.
struct Settings: Codable, Equatable {
    static let english = "E"
    static let subtitlesOff = "off"

    /// Language of the app's own text; nil = the device's language.
    var appLanguage: String? = nil
    /// Library (video) language, JW code ("E" = English).
    var languageCode: String = Settings.english
    var languageName: String = "English"
    /// Streaming quality; nil = Auto.
    var streamQuality: String? = nil
    /// Download quality; nil = ask every time.
    var downloadQuality: String? = nil
    var wifiOnlyDownloads: Bool = false
    /// Default subtitles: nil = follow the video language, "off", or a language.
    var subtitleLanguage: String? = nil
    /// Languages picked (subtitles, a video's language in the player, the Bible's language) and how often,
    /// most recent first. Every language list puts the most used ones on top.
    var languageUses: [LanguageUse] = []
    /// Language of the Bible tab; nil = follow the video language, else a language picked (kept).
    var bibleLanguage: String? = nil
    var subtitleScale: Double = 1
    var backgroundPlayback: Bool = true
    var autoPictureInPicture: Bool = true
    var autoplayNext: Bool = true
    var notifyBroadcasting: Bool = true
    var notifyNews: Bool = true
    var listenSaver: ListenSaver = .mobileData
    /// "charcoal", "navy", "tweed", "oxford", "linen"; nil = not picked yet (the app asks once).
    var theme: String? = nil
    /// The year whose "Start a new run?" card was answered (January, Bible tab); 0 = none.
    var runOfferYear: Int = 0
    /// The run whose "Whole Bible heard" card was put away; 0 = none.
    var runCompleteSeen: Int64 = 0

    /// Every language picked, the most used first (the more recent first on a tie).
    var languagesByUse: [String] {
        languageUses.enumerated().sorted { a, b in
            a.element.count != b.element.count ? a.element.count > b.element.count : a.offset < b.offset
        }.map(\.element.code)
    }

    /// The two languages picked most, English until two are used.
    var pinnedLanguages: [String] {
        var out: [String] = []
        for code in languagesByUse + [Settings.english] where !out.contains(code) { out.append(code) }
        return Array(out.prefix(2))
    }

    /// Of [pinnedLanguages], those really picked before (labelled "most used").
    var mostUsedLanguages: [String] { pinnedLanguages.filter { code in languageUses.contains { $0.code == code } } }

    var bibleLanguageCode: String { bibleLanguage ?? languageCode }

    init() {}

    init(from decoder: Decoder) throws {
        let d = Settings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appLanguage = try? c.decodeIfPresent(String.self, forKey: .appLanguage)
        languageCode = (try? c.decodeIfPresent(String.self, forKey: .languageCode)) ?? d.languageCode
        languageName = (try? c.decodeIfPresent(String.self, forKey: .languageName)) ?? d.languageName
        streamQuality = try? c.decodeIfPresent(String.self, forKey: .streamQuality)
        downloadQuality = try? c.decodeIfPresent(String.self, forKey: .downloadQuality)
        wifiOnlyDownloads = (try? c.decodeIfPresent(Bool.self, forKey: .wifiOnlyDownloads)) ?? d.wifiOnlyDownloads
        subtitleLanguage = try? c.decodeIfPresent(String.self, forKey: .subtitleLanguage)
        languageUses = (try? c.decodeIfPresent([LanguageUse].self, forKey: .languageUses)) ?? []
        bibleLanguage = try? c.decodeIfPresent(String.self, forKey: .bibleLanguage)
        subtitleScale = (try? c.decodeIfPresent(Double.self, forKey: .subtitleScale)) ?? 1
        backgroundPlayback = (try? c.decodeIfPresent(Bool.self, forKey: .backgroundPlayback)) ?? true
        autoPictureInPicture = (try? c.decodeIfPresent(Bool.self, forKey: .autoPictureInPicture)) ?? true
        autoplayNext = (try? c.decodeIfPresent(Bool.self, forKey: .autoplayNext)) ?? true
        notifyBroadcasting = (try? c.decodeIfPresent(Bool.self, forKey: .notifyBroadcasting)) ?? true
        notifyNews = (try? c.decodeIfPresent(Bool.self, forKey: .notifyNews)) ?? true
        listenSaver = (try? c.decodeIfPresent(ListenSaver.self, forKey: .listenSaver)) ?? .mobileData
        theme = try? c.decodeIfPresent(String.self, forKey: .theme)
        runOfferYear = (try? c.decodeIfPresent(Int.self, forKey: .runOfferYear)) ?? 0
        runCompleteSeen = (try? c.decodeIfPresent(Int64.self, forKey: .runCompleteSeen)) ?? 0
    }
}

@MainActor
@Observable
final class SettingsStore {
    private static let key = "jw_pocket_settings"
    /// Languages remembered for the counts.
    private static let maxUses = 12

    private(set) var current: Settings
    /// Nothing saved yet: the first start after installing.
    let firstRun: Bool

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let s = try? JSONDecoder().decode(Settings.self, from: data) {
            current = s
            firstRun = false
        } else {
            current = Settings()
            firstRun = true
        }
        L10n.use(AppLanguage.effective(current.appLanguage))
    }

    func update(_ change: (inout Settings) -> Void) {
        var s = current
        change(&s)
        guard s != current else { return }
        current = s
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// The default language of videos and audio; subtitles and the Bible that follow it change with it.
    func setLanguage(_ code: String, _ name: String) { update { $0.languageCode = code; $0.languageName = name } }

    /// The Bible is read in [code] from now on. The pick counts in [Settings.languageUses] like a language
    /// picked in the player: the video language doesn't count (lists offer it anyway).
    func setBibleLanguage(_ code: String) { update { $0.bibleLanguage = code; $0.languageUses = Self.withPick($0, code) } }

    func setSubtitleLanguage(_ choice: String?) {
        update { s in
            if let choice, choice != Settings.subtitlesOff { s.languageUses = Self.withUse(s, choice) }
            s.subtitleLanguage = choice
        }
    }

    /// A language picked for one video in the player counts toward the pinned languages.
    func recordLanguageUse(_ code: String) {
        update { s in s.languageUses = Self.withPick(s, code) }
    }

    /// The "What's new" cards already shown (their keys). Saved on their own, so marking them on a fresh
    /// install's first start doesn't save the settings (that start is still the first run if it ends early).
    private(set) var featuresSeen: Set<String> = Set(UserDefaults.standard.stringArray(forKey: SettingsStore.featuresKey) ?? [])
    private static let featuresKey = "jw_pocket.features_seen"

    /// "What's new" cards: [keys] were shown (or are old news), never again.
    func markFeaturesSeen(_ keys: [String]) {
        featuresSeen.formUnion(keys)
        UserDefaults.standard.set(featuresSeen.sorted(), forKey: Self.featuresKey)
    }

    #if DEBUG
    /// Screenshots: show the cards again (or not).
    func setFeaturesSeen(_ keys: Set<String>) {
        featuresSeen = keys
        UserDefaults.standard.set(featuresSeen.sorted(), forKey: Self.featuresKey)
    }
    #endif

    func setAppLanguage(_ tag: String?) {
        update { $0.appLanguage = tag }
        L10n.use(AppLanguage.effective(tag))
    }

    /// A language picked for something (a video, the Bible): counted, unless it's the video language anyway.
    private static func withPick(_ s: Settings, _ code: String) -> [LanguageUse] { code == s.languageCode ? s.languageUses : withUse(s, code) }

    private static func withUse(_ s: Settings, _ code: String) -> [LanguageUse] {
        let count = s.languageUses.first { $0.code == code }?.count ?? 0
        return Array(([LanguageUse(code: code, count: count + 1)] + s.languageUses.filter { $0.code != code }).prefix(maxUses))
    }
}

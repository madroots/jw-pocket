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
    var languageUses: [LanguageUse] = []
    /// Language of the Bible tab; nil = follow the video language.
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

    /// The two languages picked most (more recent first on a tie), English until two are used.
    var pinnedLanguages: [String] {
        let ranked = languageUses.enumerated().sorted { a, b in
            a.element.count != b.element.count ? a.element.count > b.element.count : a.offset < b.offset
        }.map(\.element.code)
        var out: [String] = []
        for code in ranked + [Settings.english] where !out.contains(code) { out.append(code) }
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

    func setBibleLanguage(_ code: String?) { update { $0.bibleLanguage = code } }

    func setSubtitleLanguage(_ choice: String?) {
        update { s in
            if let choice, choice != Settings.subtitlesOff { s.languageUses = Self.withUse(s, choice) }
            s.subtitleLanguage = choice
        }
    }

    /// A language picked for one video in the player counts toward the pinned languages.
    func recordLanguageUse(_ code: String) {
        update { s in if code != s.languageCode { s.languageUses = Self.withUse(s, code) } }
    }

    func setAppLanguage(_ tag: String?) {
        update { $0.appLanguage = tag }
        L10n.use(AppLanguage.effective(tag))
    }

    private static func withUse(_ s: Settings, _ code: String) -> [LanguageUse] {
        let count = s.languageUses.first { $0.code == code }?.count ?? 0
        return Array(([LanguageUse(code: code, count: count + 1)] + s.languageUses.filter { $0.code != code }).prefix(maxUses))
    }
}

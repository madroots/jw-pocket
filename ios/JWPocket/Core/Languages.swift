import Foundation
import Network
import Observation

/// The 100+ library languages, sorted by their own name.
@MainActor
@Observable
final class LanguageRepository {
    private(set) var languages: [Language] = []
    private let api: MediatorAPI

    init(api: MediatorAPI) { self.api = api }

    func load(_ uiLanguage: String) {
        Task {
            if let cached = await api.languages(uiLanguage, fresh: false) { languages = sorted(cached.languages) }
            if let fresh = await api.languages(uiLanguage, fresh: true) { languages = sorted(fresh.languages) }
        }
    }

    func name(_ code: String) -> String { languages.first { $0.code == code }?.vernacular ?? code }

    /// The library language spoken in [locale] ("sk"), not a sign language.
    func forLocale(_ locale: String) -> Language? {
        languages.first { !$0.isSignLanguage && $0.locale?.lowercased() == locale.lowercased() }
    }

    private func sorted(_ list: [Language]) -> [Language] { list.sorted { $0.vernacular.lowercased() < $1.vernacular.lowercased() } }
}

/// [url] nil = no subtitles. [missing]: the wanted language wasn't available.
struct ResolvedSubtitle { let url: String?; let language: String?; var missing = false }

/// The other language versions of a video: their subtitles, and their own files when a video is
/// played in another language. Every language version is the same edit, so times line up.
actor SubtitleRepository {
    private let api: MediatorAPI
    private var versions: [String: Video] = [:]

    init(api: MediatorAPI) { self.api = api }

    nonisolated func supportsOtherLanguages(_ video: Video) -> Bool {
        video.languageAgnosticNaturalKey != nil && !(video.availableLanguages ?? []).isEmpty
    }

    func resolve(_ video: Video, videoLanguage: String, choice: String?) async -> ResolvedSubtitle {
        let own = ResolvedSubtitle(url: video.subtitleUrl, language: video.subtitleUrl != nil ? videoLanguage : nil)
        if choice == Settings.subtitlesOff { return ResolvedSubtitle(url: nil, language: nil) }
        guard let choice, choice != videoLanguage else { return own }
        guard (video.availableLanguages ?? []).contains(choice) else { var r = own; r.missing = true; return r }
        if let url = await version(video, choice)?.subtitleUrl { return ResolvedSubtitle(url: url, language: choice) }
        var r = own; r.missing = true; return r
    }

    /// [video] as published in [language], or nil when it isn't or can't be reached.
    func version(_ video: Video, _ language: String) async -> Video? {
        guard let key = video.languageAgnosticNaturalKey else { return nil }
        let cacheKey = "\(language)|\(key)"
        if let v = versions[cacheKey] { return v }
        guard let v = await api.mediaItem(language, key) else { return nil }
        versions[cacheKey] = v
        return v
    }

    /// Languages to offer over [video]: those it exists in, minus sign languages and its own, pinned first.
    static func otherLanguages(_ video: Video, own: String, languages: [Language], pinned: [String]) -> [Language] {
        guard let available = video.availableLanguages.map(Set.init) else { return [] }
        return pinnedFirst(languages.filter { available.contains($0.code) && $0.code != own && !$0.isSignLanguage }, pinned)
    }

    static func subtitleLanguages(_ languages: [Language], pinned: [String]) -> [Language] {
        pinnedFirst(languages.filter { !$0.isSignLanguage }, pinned)
    }

    private static func pinnedFirst(_ list: [Language], _ pinned: [String]) -> [Language] {
        let rank = Dictionary(uniqueKeysWithValues: pinned.enumerated().map { ($1, $0) })
        return list.sorted { a, b in
            let ra = rank[a.code] ?? Int.max, rb = rank[b.code] ?? Int.max
            return ra != rb ? ra < rb : a.vernacular.lowercased() < b.vernacular.lowercased()
        }
    }
}

enum TipKind: String, Codable { case videoLanguage = "VideoLanguage", subtitles = "Subtitles" }

/// "You keep picking [language] for [kind]: make it the default?"
struct LanguageTip: Equatable { let kind: TipKind; let language: String }

/// Notices when someone keeps switching video after video to the same language or subtitles,
/// and offers once to make it the default (after 4 different videos within 21 days).
@MainActor
@Observable
final class LanguageTips {
    static let picks = 4
    static let windowMs: Int64 = 21 * 24 * 60 * 60_000
    private struct Pick: Codable { let key: String; let videoId: String; let at: Int64 }
    private let picksKey = "jw_pocket_tips.language_picks"
    private let toldKey = "jw_pocket_tips.language_told"
    private let settings: SettingsStore
    private(set) var tip: LanguageTip?

    init(settings: SettingsStore) { self.settings = settings }

    func record(_ kind: TipKind, _ language: String, videoId: String) {
        if isDefault(kind, language) { return }
        let key = kind.rawValue + "|" + language
        if told().contains(key) { return }
        let now = nowMs()
        let list = savedPicks().filter { now - $0.at < Self.windowMs } + [Pick(key: key, videoId: videoId, at: now)]
        save(list)
        if Set(list.filter { $0.key == key }.map(\.videoId)).count >= Self.picks { tip = LanguageTip(kind: kind, language: language) }
    }

    func accept(_ tip: LanguageTip, languageName: String) {
        switch tip.kind {
        case .videoLanguage: settings.setLanguage(tip.language, languageName)
        case .subtitles: settings.setSubtitleLanguage(tip.language)
        }
        dismiss(tip)
    }

    func dismiss(_ tip: LanguageTip) {
        let key = tip.kind.rawValue + "|" + tip.language
        UserDefaults.standard.set(Array(told().union([key])), forKey: toldKey)
        save(savedPicks().filter { $0.key != key })
        if self.tip == tip { self.tip = nil }
    }

    private func isDefault(_ kind: TipKind, _ language: String) -> Bool {
        let s = settings.current
        switch kind {
        case .videoLanguage: return language == s.languageCode
        case .subtitles: return language == (s.subtitleLanguage ?? s.languageCode)
        }
    }

    private func told() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: toldKey) ?? []) }
    private func savedPicks() -> [Pick] {
        guard let data = UserDefaults.standard.data(forKey: picksKey) else { return [] }
        return (try? JSONDecoder().decode([Pick].self, from: data)) ?? []
    }
    private func save(_ list: [Pick]) {
        if let data = try? JSONEncoder().encode(Array(list.suffix(60))) { UserDefaults.standard.set(data, forKey: picksKey) }
    }
}

/// Online or not, and whether the connection costs data (mobile data, hotspots, Low Data Mode).
@MainActor
@Observable
final class NetworkMonitor {
    private(set) var online = true
    private(set) var metered = false
    private(set) var onWifi = true
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let online = path.status == .satisfied
            let metered = path.isExpensive || path.isConstrained
            let wifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            Task { @MainActor in
                self?.online = online
                self?.metered = metered
                self?.onWifi = wifi
            }
        }
        monitor.start(queue: DispatchQueue(label: "jwpocket.network"))
    }
}

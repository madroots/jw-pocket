import AVFoundation
import Observation
import SwiftUI
import UIKit
import UserNotifications

/// The tabs, in the Android app's order.
enum Tab: String, CaseIterable, Hashable {
    case home, browse, bible, search, library

    var label: String {
        switch self {
        case .home: return t("nav_home")
        case .browse: return t("nav_browse")
        case .bible: return t("nav_bible")
        case .search: return t("nav_search")
        case .library: return t("nav_library")
        }
    }

    /// SF Symbols: filled for the tab you're on, outlined for the others.
    var icon: String {
        switch self {
        case .home: return "house"
        case .browse: return "square.grid.2x2"
        case .bible: return "book"
        case .search: return "magnifyingglass"
        case .library: return "play.square.stack"
        }
    }
}

/// Window-level state: which tab, the full player, details asked for by a notification.
@MainActor
@Observable
final class UIState {
    var tab: Tab = .home
    var expanded = false
    var fullscreen = false
    /// The video whose details sheet is open, and the row it came from.
    var details: DetailsRequest?
    /// Bumped to pop a tab back to its first page.
    var popToRoot: [Tab: Int] = [:]
    /// Pages pushed on each tab.
    var paths: [Tab: [Route]] = [:]
    /// While the theme picker previews a theme.
    var previewPalette: PocketPalette?
    var splashDone = false
    /// What the Bible screens show (now, a past run or a year) and the Runs windows open over them.
    let runs = RunsUI()
    /// The guided tour of reading cycles (What's new › Show me): its step, nil = no tour.
    var tour: TourStep?
    /// Where the Bible tab's ⋮ is on the screen (global), set by the button while the tour lights it.
    var tourMenuFrame: CGRect = .zero
    /// The message at the bottom (with Undo), if any.
    var snack: Snack?

    func open(_ tab: Tab, _ route: Route? = nil) {
        self.tab = tab
        var path: [Route] = []
        if let route { path.append(route) }
        paths[tab] = path
    }
}

/// What the Bible grids show: the current reading run, a past run (looking back) or a calendar year.
enum RunView: Hashable {
    case current
    case run(Int64)
    case year(Int)
}

/// The steps of the reading cycles tour.
enum TourStep {
    /// The ⋮ of the Bible tab is lit: tap it.
    case menu
    /// The menu's Reading cycles entry is lit: tap it.
    case entry
    /// The Reading cycles sheet is open: a last word, then the tour ends.
    case sheet
}

/// Which Runs window is open over the Bible tab.
enum RunsWindow: String, Identifiable {
    case picker, newRun
    var id: String { rawValue }
}

/// Looking back on the Bible tab: what is shown, and the Runs windows (also opened from elsewhere: the
/// guided tour and the screenshot launch arguments).
@MainActor
@Observable
final class RunsUI {
    var view: RunView = .current
    var window: RunsWindow?
    /// The run whose pencil was tapped in the Runs sheet.
    var editing: Int64?
    /// Asking "Delete run …?" in the edit window.
    var confirmingDelete = false
}

/// A short message at the bottom, with an optional action (Undo). [sticky]: stays until replaced (screenshots).
struct Snack: Identifiable {
    let id = UUID()
    let message: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil
    var long = false
    var sticky = false
}

struct DetailsRequest: Identifiable {
    let video: Video
    let row: [Video]
    var id: String { video.id }
}

/// Everything the app shares, created once (the Android app's CoreGraph + media graph).
@MainActor
@Observable
final class AppModel {
    let api: MediatorAPI
    let settings = SettingsStore()
    let library: LibraryRepository
    let languages: LanguageRepository
    let subtitles: SubtitleRepository
    let bible: BibleRepository
    let progress: ProgressStore
    let runs: RunsStore
    let history: HistoryStore
    let favorites = FavoritesStore()
    let downloads = DownloadsRepository()
    let player = PlayerEngine()
    let tips: LanguageTips
    let network = NetworkMonitor()
    let ui = UIState()
    @ObservationIgnored private var askedNotifications = UserDefaults.standard.bool(forKey: "jw_pocket.asked_notifications")

    init() {
        api = MediatorAPI(cacheDir: Self.notBackedUp("json"))
        library = LibraryRepository(api: api)
        languages = LanguageRepository(api: api)
        subtitles = SubtitleRepository(api: api)
        bible = BibleRepository(api: api, dir: Self.notBackedUp("bible"))
        tips = LanguageTips(settings: settings)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "shotLegacy") { Self.writeLegacyProgress() }
        #endif
        // Progress saved before runs and History existed fills both, once.
        let saved = ProgressStore.load()
        runs = RunsStore(progress: saved, firstRunName: t("runs_first_run"))
        history = HistoryStore(progress: saved)
        progress = ProgressStore(saved, runs: runs, history: history)
        // A fresh install has nothing new: every What's new card counts as seen from its first start.
        if settings.firstRun { settings.markFeaturesSeen(WhatsNew.all.map(\.key)) }
        downloads.app = self
        player.app = self
        languages.load(settings.current.languageCode)
        if settings.firstRun { matchDeviceLanguage() }
        // Clips ("Share a moment") are gone: free the space earlier versions used for them.
        Task.detached(priority: .background) {
            let files = FileManager.default
            try? files.removeItem(at: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("clips"))
            try? files.removeItem(at: files.temporaryDirectory.appendingPathComponent("shared", isDirectory: true))
        }
    }

    #if DEBUG
    /// Screenshots (`-shotLegacy YES`): what an iPhone with 1.19 has saved, without runs.json and history.json,
    /// so the run shows how an update moves it: Genesis 1 heard in English and later in Spanish (one chapter,
    /// the earliest date), Genesis 2 marked by hand (no date), Genesis 3 a minute in, and a video half watched.
    private static func writeLegacyProgress() {
        let day: Int64 = 86_400_000
        let start = Int64(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2025, month: 3, day: 2, hour: 9))!.timeIntervalSince1970 * 1000)
        func chapter(_ language: String, _ n: Int) -> Video {
            Video(naturalKey: "bible:\(language):1:\(n)", languageAgnosticNaturalKey: "bible:1:\(n)", primaryCategory: "bible", title: "Genesis \(n)", duration: 300,
                  files: [MediaFile(progressiveDownloadURL: "https://example.org/\(language)\(n).mp3", label: Video.audioQuality, filesize: 1, subtitles: nil, mimetype: "audio/mpeg")])
        }
        let video = Video(naturalKey: "pub-legacy_1_VIDEO", title: "Legacy video", duration: 600)
        let progress = [
            WatchState(video: chapter("E", 1), positionMs: 0, durationMs: 300_000, finished: true, updatedAt: start),
            WatchState(video: chapter("S", 1), positionMs: 0, durationMs: 300_000, finished: true, updatedAt: start + 40 * day),
            WatchState(video: chapter("E", 2), positionMs: 0, durationMs: 300_000, finished: true, updatedAt: 0),
            WatchState(video: chapter("E", 3), positionMs: 60_000, durationMs: 300_000, finished: false, updatedAt: start + 41 * day),
            WatchState(video: video, positionMs: 300_000, durationMs: 600_000, finished: false, updatedAt: start + 42 * day),
        ]
        JSONFile<[WatchState]>("progress.json").replaceNow(progress)
        JSONFile<[Int]>("runs.json").replaceNow(nil)
        JSONFile<[Int]>("history.json").replaceNow(nil)
    }
    #endif

    /// A folder in Application Support for what can be downloaded again (API copies, Bible
    /// texts): kept offline, but left out of iCloud backups so they don't fill them.
    private static func notBackedUp(_ name: String) -> URL {
        var dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        try? dir.setResourceValues(excluded)
        return dir
    }

    /// First start: videos in the device's language when the library has it.
    private func matchDeviceLanguage() {
        Task {
            guard let device = AppLanguage.device() else { return }
            for _ in 0..<40 where languages.languages.isEmpty { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard let match = languages.forLocale(device), settings.current.languageCode == Settings.english, match.code != Settings.english else { return }
            changeLibraryLanguage(match.code, match.vernacular)
        }
    }

    /// The default video language; the library reloads in it.
    func changeLibraryLanguage(_ code: String, _ name: String) {
        settings.setLanguage(code, name)
        Task { await library.clearMemory() }
        languages.load(code)
    }

    /// Makes a tip's choice the default; a new video language reloads the library in it.
    func acceptTip(_ tip: LanguageTip) {
        tips.accept(tip, languageName: languages.name(tip.language))
        if tip.kind == .videoLanguage {
            Task { await library.clearMemory() }
            languages.load(tip.language)
        }
    }

    /// The first download asks once to notify (when it finishes in the background).
    func askNotificationPermissionOnce() {
        guard !askedNotifications else { return }
        askedNotifications = true
        UserDefaults.standard.set(true, forKey: "jw_pocket.asked_notifications")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { @Sendable _, _ in }
    }

    /// Shows [message] at the bottom; [action] (Undo) runs [onAction].
    /// [long]: for undoing something bigger (a deleted run).
    func snack(_ message: String, action: String? = nil, long: Bool = false, onAction: (() -> Void)? = nil) {
        #if DEBUG
        let sticky = UserDefaults.standard.string(forKey: "shotTheme") != nil
        #else
        let sticky = false
        #endif
        ui.snack = Snack(message: message, action: action, onAction: onAction, long: long, sticky: sticky)
    }

    /// Starts a run with an Undo message ("2027 started. 2026 stays blue."); back to now.
    func startRun(_ name: String, color: Int) {
        let ending = runs.state.current
        let started = runs.startRun(name, color: color)
        ui.runs.view = .current
        let newName = runs.state.run(started.runId)?.name ?? name
        // Starting a run in January answers that year's "Start a new run?" card too.
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        if now.month == 1, let year = now.year { settings.update { $0.runOfferYear = year } }
        let message = ending.map { t("runs_started", newName, $0.name, runColourName($0.color)) } ?? t("runs_started_first", newName)
        snack(message, action: t("runs_undo")) { [weak self] in
            guard let self, self.runs.undoStart(started) else { return }
            // Looking at the run that is current again: that's now.
            if let old = ending, self.ui.runs.view == .run(old.id) { self.ui.runs.view = .current }
            // Its name now (it may have been renamed meanwhile).
            if let old = ending { self.snack(t("runs_back_to", self.runs.state.run(old.id)?.name ?? old.name)) }
        }
    }

    /// "Delete run …?" › Delete: the edit window and the Runs sheet close (the Undo message shows under them), the run goes.
    func confirmDeleteRun(_ run: ReadingRun) {
        ui.runs.confirmingDelete = false
        ui.runs.editing = nil
        ui.runs.window = nil
        deleteRun(run)
    }

    /// Deletes a run with an Undo message ("Deleted run 2025", for longer than the others). Looking at the
    /// deleted run, at the run that is current again, or at a year it emptied, goes back to now.
    func deleteRun(_ run: ReadingRun) {
        let label = runLabel(run)
        guard let deleted = runs.delete(run.id) else { return }
        switch ui.runs.view {
        case .run(let id) where id == deleted.run.id || id == deleted.madeCurrent: ui.runs.view = .current
        case .year(let year) where runs.state.yearHeard(year).isEmpty: ui.runs.view = .current
        default: break
        }
        snack(t("runs_deleted", label), action: t("runs_undo"), long: true) { [weak self] in
            guard let self, self.runs.undoDelete(deleted), deleted.madeCurrent != nil else { return }
            self.snack(t("runs_back_to", run.name))
        }
    }

    func openDetails(_ video: Video, row: [Video]) { ui.details = DetailsRequest(video: video, row: row) }

    func play(_ video: Video, row: [Video], fromStart: Bool = false) {
        player.play(video, row: row, fromStart: fromStart)
        ui.details = nil
        ui.expanded = true
    }

    var palette: PocketPalette { ui.previewPalette ?? PocketPalette.of(settings.current.theme) }
}

@MainActor
enum UIApplicationStateProvider {
    static func isBackground() -> Bool { UIApplication.shared.applicationState != .active }
}

/// Which way the screen may turn: upright, except the full-screen video (as on Android).
enum OrientationLock {
    @MainActor static var mask: UIInterfaceOrientationMask = .portrait

    @MainActor static func set(landscape: Bool) {
        mask = landscape ? .landscape : .portrait
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait)) { @Sendable _ in }
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NewVideoCheck.register(app: model)
        NewVideoCheck.sync(model.settings.current)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])
        Task { await model.player.restoreLastSession() }
        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        model.downloads.backgroundCompletion = completionHandler
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// A tapped new-video notification shows that video's details.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let video = NewVideoNotifier.video(from: response.notification.request.content.userInfo)
        Task { @MainActor in
            if let video { self.model.openDetails(video, row: [video]) }
            completionHandler()
        }
    }
}

@main
struct JWPocketApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.model)
        }
    }
}

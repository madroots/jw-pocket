import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

/// The library rows the phone watches for new videos, each with its own switch in Settings.
enum NewVideoKind: String, CaseIterable {
    case broadcasting = "Broadcasting"
    /// "News and Announcements": nearly all Governing Body updates, plus a few announcements.
    case news = "News"

    var categoryKey: String { self == .broadcasting ? "StudioMonthlyPrograms" : "StudioNewsReports" }
    var line: String { self == .broadcasting ? t("notify_new_broadcasting") : t("notify_new_news") }
    func enabled(_ s: Settings) -> Bool { self == .broadcasting ? s.notifyBroadcasting : s.notifyNews }
}

/// The daily look for new videos (a background refresh while any switch is on), and the
/// notifications it posts; tapping one opens the video's details, as on Android.
@MainActor
enum NewVideoCheck {
    static let taskId = "app.jwpocket.newvideos"
    private static let lastCheckKey = "jw_pocket_new_videos.last_check"
    /// More than this at once means a long gap offline; the rest wait in the library.
    private static let maxPerCheck = 3

    static func register(app: AppModel) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: DispatchQueue.main) { @Sendable task in
            guard let refresh = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            Task { @MainActor in
                let work = Task { await run(app: app) }
                refresh.expirationHandler = { work.cancel() }
                let ok = await work.value
                // After the look, so the next one counts from it.
                schedule(app.settings.current)
                refresh.setTaskCompleted(success: ok)
            }
        }
    }

    /// Matches the scheduled work to [settings]. A kind turned off forgets what it saw, so
    /// turning it back on starts quietly instead of announcing the backlog.
    static func sync(_ settings: Settings) {
        for kind in NewVideoKind.allCases where !kind.enabled(settings) { SeenVideos.clear(kind) }
        if NewVideoKind.allCases.contains(where: { $0.enabled(settings) }) { schedule(settings) }
        else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId) }
    }

    /// The next look a day after the last good one (as soon as iOS allows when that's past).
    /// Asking again on every move to the background keeps the same time, so it isn't pushed
    /// further away each time the app is used.
    static func schedule(_ settings: Settings) {
        guard NewVideoKind.allCases.contains(where: { $0.enabled(settings) }) else { return }
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        let due = Date(timeIntervalSince1970: last + 24 * 60 * 60)
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = due > Date() ? due : nil
        try? BGTaskScheduler.shared.submit(request)
    }

    /// iPhones decide themselves when background refresh runs; a look when the app opens
    /// (at most twice a day) makes sure nothing new is missed.
    static func checkIfDue(app: AppModel) {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        guard Date().timeIntervalSince1970 - last > 12 * 60 * 60 else { return }
        Task { _ = await run(app: app) }
    }

    /// Loads each watched row fresh and announces videos published after the newest one seen
    /// last time. The first look only records that video, so installing never floods.
    @discardableResult
    static func run(app: AppModel) async -> Bool {
        let settings = app.settings.current
        var ok = true
        for kind in NewVideoKind.allCases where kind.enabled(settings) {
            guard let media = await app.api.category(settings.languageCode, kind.categoryKey, fresh: true)?.media else { ok = false; continue }
            guard let newest = media.filter({ $0.firstPublished != nil }).max(by: { $0.firstPublished! < $1.firstPublished! }) else { continue }
            if let seen = SeenVideos.get(kind) {
                let fresh = media.filter { v in
                    guard let p = v.firstPublished else { return false }
                    return p > seen.published && v.seenKey != seen.key
                }.sorted { ($0.firstPublished ?? "") > ($1.firstPublished ?? "") }
                await NewVideoNotifier.post(kind, Array(fresh.prefix(maxPerCheck)))
            }
            SeenVideos.set(kind, newest)
        }
        // Only a look that reached every row counts; otherwise the next chance tries again.
        if ok { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey) }
        return ok
    }
}

extension Video {
    /// Stable across library languages, so switching language doesn't make old videos new.
    var seenKey: String { languageAgnosticNaturalKey ?? id }
}

private enum SeenVideos {
    static func get(_ kind: NewVideoKind) -> (key: String, published: String)? {
        let d = UserDefaults.standard
        guard let key = d.string(forKey: "jw_pocket_new_videos.\(kind.rawValue)_key") else { return nil }
        return (key, d.string(forKey: "jw_pocket_new_videos.\(kind.rawValue)_published") ?? "")
    }
    static func set(_ kind: NewVideoKind, _ video: Video) {
        let d = UserDefaults.standard
        d.set(video.seenKey, forKey: "jw_pocket_new_videos.\(kind.rawValue)_key")
        d.set(video.firstPublished, forKey: "jw_pocket_new_videos.\(kind.rawValue)_published")
    }
    static func clear(_ kind: NewVideoKind) {
        let d = UserDefaults.standard
        d.removeObject(forKey: "jw_pocket_new_videos.\(kind.rawValue)_key")
        d.removeObject(forKey: "jw_pocket_new_videos.\(kind.rawValue)_published")
    }
}

/// Posts "new video" notifications with the video's thumbnail.
enum NewVideoNotifier {
    static let videoKey = "app.jwpocket.NEW_VIDEO"

    static func post(_ kind: NewVideoKind, _ videos: [Video]) async {
        guard !videos.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        // Oldest first, so the newest ends up on top.
        for video in videos.reversed() {
            let content = UNMutableNotificationContent()
            content.title = video.title
            content.body = kind.line
            content.sound = .default
            content.threadIdentifier = "new_videos"
            if let data = try? JSONEncoder().encode(video), let json = String(data: data, encoding: .utf8) {
                content.userInfo = [videoKey: json]
            }
            if let attachment = await thumbnail(video) { content.attachments = [attachment] }
            let request = UNNotificationRequest(identifier: "new-\(video.seenKey)", content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    /// The video a tapped notification asks to show.
    static func video(from userInfo: [AnyHashable: Any]) -> Video? {
        guard let json = userInfo[videoKey] as? String, let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Video.self, from: data)
    }

    private static func thumbnail(_ video: Video) async -> UNNotificationAttachment? {
        guard let s = video.thumbnailUrl, let url = URL(string: s),
              let result = try? await URLSession.shared.data(from: url) else { return nil }
        let data = result.0
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notify-\(abs(stableHash(video.seenKey))).jpg")
        guard (try? data.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "thumb", url: file)
    }
}

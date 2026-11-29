import Foundation
import Observation
import UserNotifications

enum DownloadStatus: String, Codable { case queued = "Queued", downloading = "Downloading", waiting = "Waiting", paused = "Paused", done = "Done", failed = "Failed" }

struct DownloadItem: Codable, Hashable, Identifiable {
    var video: Video
    var quality: String
    /// Library language the video was fetched in.
    var language: String
    var status: DownloadStatus
    var bytes: Int64 = 0
    var totalBytes: Int64 = 0
    var addedAt: Int64 = nowMs()
    /// File name inside the downloads folder once done.
    var fileName: String?
    var subtitleLanguage: String?
    /// The download holds the version in this language, picked in the player; nil = the library language.
    var spoken: String?

    var id: String { video.id }
    var progress: Double { totalBytes > 0 ? min(Double(bytes) / Double(totalBytes), 1) : (status == .done ? 1 : 0) }
    var isDone: Bool { status == .done }
    var isActive: Bool { status == .downloading || status == .queued || status == .waiting }
}

struct StorageInfo { let downloadsBytes: Int64; let freeBytes: Int64 }

/// Downloads in the background (URLSession background transfers keep going when the app is
/// closed), resume after a dropped connection, wait for Wi-Fi when asked, and keep the
/// subtitles with the video so they work offline. One place for every download.
@MainActor
@Observable
final class DownloadsRepository: NSObject {
    static let sessionId = "app.jwpocket.downloads"

    private(set) var items: [String: DownloadItem] = [:]
    private let file = JSONFile<[DownloadItem]>("downloads.json")
    let dir: URL
    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var resumeData: [String: Data] = [:]
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored var backgroundCompletion: (() -> Void)?
    @ObservationIgnored weak var app: AppModel?

    override init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("downloads")
        super.init()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var excluded = URLResourceValues(); excluded.isExcludedFromBackup = true
        var d = dir; try? d.setResourceValues(excluded)
        for item in file.read() ?? [] { items[item.id] = item }
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionId)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        // Pick up the transfers that kept running while the app was closed.
        session.getAllTasks { @Sendable tasks in
            let found = tasks.compactMap { $0 as? URLSessionDownloadTask }.compactMap { t in t.taskDescription.map { ($0, t) } }
            Task { @MainActor in
                for (id, t) in found { self.tasks[id] = t }
                for (id, item) in self.items where item.isActive && self.tasks[id] == nil { self.start(id) }
            }
        }
    }

    var sorted: [DownloadItem] { items.values.sorted { $0.addedAt > $1.addedAt } }

    func get(_ id: String) -> DownloadItem? { items[id] }
    func isDownloaded(_ id: String) -> Bool { items[id]?.isDone == true }

    /// Local file of a finished download.
    func localURL(_ id: String) -> URL? {
        guard let item = items[id], item.isDone, let name = item.fileName else { return nil }
        let url = dir.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// `spoken`: `video` is the version in this language, picked in the player.
    func download(_ video: Video, quality: String, language: String, spoken: String? = nil) {
        if let existing = items[video.id], existing.status != .failed { return }
        let total = video.file(quality)?.filesize ?? 0
        items[video.id] = DownloadItem(video: video, quality: quality, language: language, status: .queued, totalBytes: total, spoken: spoken)
        scheduleSave()
        start(video.id)
        Task { await saveSubtitles(video, language: spoken ?? language) }
        app?.askNotificationPermissionOnce()
    }

    /// Downloads `video` as the player plays it: in `spoken`, the language picked in the player
    /// for this video, when there is one (`language` is the library language). The download keeps
    /// the video's id, so progress, favorites and the downloaded mark stay with it, but holds that
    /// language's file, subtitles and title, and plays in it. A video has one download: one in
    /// another language is replaced.
    func downloadAsPlaying(_ video: Video, quality: String, language: String, spoken: String?) {
        let asked = spoken == language ? nil : spoken
        Task {
            var copy = video
            if let asked {
                // Already looked up for playing it, so this comes from memory.
                guard let app, let version = await app.subtitles.version(video, asked) else { return }
                copy.title = version.title
                copy.files = version.files
            }
            if let existing = items[video.id], existing.spoken != asked { remove(video.id) }
            download(copy, quality: quality, language: language, spoken: asked)
        }
    }

    /// Downloads `video` from a list or its details: while it plays in a language picked for it,
    /// in that language.
    func downloadAsHeard(_ video: Video, quality: String, language: String) {
        let spoken = app?.player.video?.id == video.id ? app?.player.spokenLanguage : nil
        downloadAsPlaying(video, quality: quality, language: language, spoken: spoken)
    }

    private func start(_ id: String) {
        guard var item = items[id] else { return }
        var task: URLSessionDownloadTask?
        if let data = resumeData.removeValue(forKey: id) ?? readResume(id) {
            let resumed = session.downloadTask(withResumeData: data)
            // Resume data keeps the Wi-Fi rule of the first request; one made under the other
            // rule starts over, so the setting always holds.
            if (Self.cellularRule(resumed) ?? allowsCellular) == allowsCellular { task = resumed } else { resumed.cancel() }
        }
        if task == nil {
            guard let urlString = item.video.file(item.quality)?.progressiveDownloadURL, let url = URL(string: urlString) else {
                item.status = .failed; items[id] = item; scheduleSave(); return
            }
            var request = URLRequest(url: url)
            request.allowsCellularAccess = allowsCellular
            task = session.downloadTask(with: request)
        }
        guard let task else { return }
        task.taskDescription = id
        tasks[id] = task
        item.status = waitingForWifi ? .waiting : .queued
        items[id] = item
        task.resume()
        scheduleSave()
    }

    private var allowsCellular: Bool { !(app?.settings.current.wifiOnlyDownloads ?? false) }

    /// The Wi-Fi rule a transfer runs under (true = may use mobile data), when the system tells.
    private nonisolated static func cellularRule(_ task: URLSessionTask) -> Bool? {
        (task.currentRequest ?? task.originalRequest)?.allowsCellularAccess
    }

    private var waitingForWifi: Bool {
        guard let app else { return false }
        return app.settings.current.wifiOnlyDownloads && !app.network.onWifi
    }

    /// Wi-Fi only changed, or the connection did. A running transfer keeps the rule of the
    /// request it started with (resume data too), so one under the old rule starts again with a
    /// fresh request; the others keep their progress and only show whether they wait for Wi-Fi.
    func requirementsChanged() {
        for (id, var item) in items where item.isActive {
            // No transfer yet (the app just started): the one found running or start() decides.
            guard let task = tasks[id] else { continue }
            if let rule = Self.cellularRule(task), rule != allowsCellular {
                tasks[id] = nil
                resumeData[id] = nil
                try? FileManager.default.removeItem(at: resumeURL(id))
                task.cancel()
                start(id)
                continue
            }
            let status: DownloadStatus = waitingForWifi ? .waiting : (item.status == .waiting ? .queued : item.status)
            if status != item.status { item.status = status; items[id] = item; scheduleSave() }
        }
    }

    func pause(_ id: String) {
        guard var item = items[id] else { return }
        item.status = .paused
        items[id] = item
        scheduleSave()
        tasks.removeValue(forKey: id)?.cancel(byProducingResumeData: { @Sendable data in
            Task { @MainActor in if let data { self.resumeData[id] = data; self.writeResume(id, data) } }
        })
    }

    func resume(_ id: String) { start(id) }

    func retry(_ id: String) {
        guard var item = items[id] else { return }
        item.status = .queued
        items[id] = item
        start(id)
    }

    func remove(_ id: String) {
        tasks.removeValue(forKey: id)?.cancel()
        resumeData[id] = nil
        if let item = items.removeValue(forKey: id), let name = item.fileName {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
        try? FileManager.default.removeItem(at: resumeURL(id))
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where f.hasPrefix(Self.safe(id) + ".") && f.hasSuffix(".vtt") {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
        scheduleSave()
    }

    func removeAll() { for id in Array(items.keys) { remove(id) } }

    func storage() -> StorageInfo {
        let used = items.values.reduce(Int64(0)) { $0 + ($1.isDone ? $1.bytes : 0) }
        let values = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return StorageInfo(downloadsBytes: used, freeBytes: values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    // MARK: Subtitles kept with downloads

    func savedSubtitle(_ id: String, language: String) -> URL? {
        let url = dir.appendingPathComponent("\(Self.safe(id)).\(language).vtt")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func saveSubtitle(_ video: Video, language: String, url: String) async {
        guard let app, savedSubtitle(video.id, language: language) == nil else { return }
        _ = await app.api.download(url, to: dir.appendingPathComponent("\(Self.safe(video.id)).\(language).vtt"))
    }

    private func saveSubtitles(_ video: Video, language: String) async {
        guard let app, !video.isAudio else { return }
        let choice = app.settings.current.subtitleLanguage
        let resolved = await app.subtitles.resolve(video, videoLanguage: language, choice: choice)
        if let url = resolved.url, let lang = resolved.language { await saveSubtitle(video, language: lang, url: url) }
        if let own = video.subtitleUrl, resolved.language != language { await saveSubtitle(video, language: language, url: own) }
    }

    // MARK: Saving

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            saveScheduled = false
            file.write(Array(items.values))
        }
    }

    nonisolated static func safe(_ id: String) -> String {
        id.map { $0.isLetter || $0.isNumber || "_.-".contains($0) ? String($0) : "_" }.joined()
    }

    private func resumeURL(_ id: String) -> URL { dir.appendingPathComponent(Self.safe(id) + ".resume") }
    private func readResume(_ id: String) -> Data? {
        let url = resumeURL(id)
        defer { try? FileManager.default.removeItem(at: url) }
        return try? Data(contentsOf: url)
    }
    private func writeResume(_ id: String, _ data: Data) { try? data.write(to: resumeURL(id)) }

    // MARK: Events from the transfer session (main actor)

    fileprivate func progressed(_ id: String, written: Int64, total: Int64) {
        guard var item = items[id], item.status != .paused else { return }
        item.bytes = written
        if total > 0 { item.totalBytes = total }
        item.status = .downloading
        items[id] = item
    }

    fileprivate func finished(_ id: String, file: URL?, failed: Bool, resume: Data?) {
        tasks[id] = nil
        guard var item = items[id] else { return }
        if item.status == .paused { return }
        if let file, !failed {
            item.status = .done
            item.fileName = file.lastPathComponent
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? nil
            item.bytes = size ?? item.totalBytes
            item.totalBytes = max(item.totalBytes, item.bytes)
            notify(item, done: true)
        } else {
            if let resume { resumeData[id] = resume; writeResume(id, resume) }
            item.status = .failed
            notify(item, done: false)
        }
        items[id] = item
        scheduleSave()
    }

    /// iPhones have no ongoing progress notifications: when a download ends while the app is
    /// out of sight, a notification says so (the Android app shows progress there).
    private func notify(_ item: DownloadItem, done: Bool) {
        guard UIApplicationStateProvider.isBackground() else { return }
        let content = UNMutableNotificationContent()
        content.title = item.video.title
        content.body = done ? t("download_done") : t("download_failed")
        content.threadIdentifier = "downloads"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "download-\(item.id)", content: content, trigger: nil))
    }
}

extension DownloadsRepository: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription else { return }
        Task { @MainActor in self.progressed(id, written: totalBytesWritten, total: totalBytesExpectedToWrite) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        // The file must be moved before this returns.
        let ext = downloadTask.originalRequest?.url?.pathExtension.isEmpty == false ? downloadTask.originalRequest!.url!.pathExtension : "mp4"
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("downloads")
        let target = dir.appendingPathComponent("\(Self.safe(id)).\(ext)")
        var moved: URL? = nil
        if (200..<300).contains(status) {
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.moveItem(at: location, to: target)) != nil { moved = target }
        }
        let result = moved
        Task { @MainActor in self.finished(id, file: result, failed: result == nil, resume: nil) }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription else { return }
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        let resume = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        Task { @MainActor in self.finished(id, file: nil, failed: true, resume: resume) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}

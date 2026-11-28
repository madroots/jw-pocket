import Foundation
import Observation

/// How far the person got in a video.
struct WatchState: Codable, Hashable {
    let video: Video
    let positionMs: Int64
    let durationMs: Int64
    let finished: Bool
    let updatedAt: Int64

    var fraction: Double { durationMs > 0 ? min(max(Double(positionMs) / Double(durationMs), 0), 1) : 0 }
    var remainingMs: Int64 { max(durationMs - positionMs, 0) }
    var canResume: Bool { !finished && positionMs > 0 }
}

func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

/// A small JSON file in Application Support, written off the main thread.
final class JSONFile<T: Codable> {
    private let url: URL
    private let queue = DispatchQueue(label: "jwpocket.jsonfile", qos: .utility)

    init(_ name: String) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(name)
    }

    func read() -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func write(_ value: T) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let url = self.url
        queue.async { try? data.write(to: url, options: .atomic) }
    }
}

/// What a thumbnail shows for one video: the watched check and the resume line. Each has its
/// own observation, so saving the position of what's playing redraws only its thumbnails.
@MainActor
@Observable
final class WatchMark {
    fileprivate(set) var finished = false
    /// How far in, while the video can be resumed.
    fileprivate(set) var fraction: Double?

    /// Changes only what differs, so unchanged marks don't redraw.
    fileprivate func update(_ state: WatchState?) {
        let f = state?.finished == true
        let r = state?.canResume == true ? state?.fraction : nil
        if finished != f { finished = f }
        if fraction != r { fraction = r }
    }
}

/// Resume positions and history, newest first (the Android app keeps them in a database).
@MainActor
@Observable
final class ProgressStore {
    private(set) var states: [String: WatchState] = [:]
    /// Newest first.
    private(set) var ordered: [WatchState] = []
    private let file = JSONFile<[WatchState]>("progress.json")
    /// Thumbnails' marks, and an unobserved copy of [states] to fill new ones from.
    @ObservationIgnored private var marks: [String: WatchMark] = [:]
    @ObservationIgnored private var latest: [String: WatchState] = [:]

    init() {
        let saved = file.read() ?? []
        apply(saved)
    }

    private func apply(_ list: [WatchState]) {
        ordered = list.sorted { $0.updatedAt > $1.updatedAt }
        var map: [String: WatchState] = [:]
        for s in ordered where map[s.video.id] == nil { map[s.video.id] = s }
        states = map
        latest = map
        for (id, mark) in marks { mark.update(map[id]) }
    }

    /// The mark of one video, for thumbnails; reading it doesn't depend on the other videos.
    func mark(_ videoId: String) -> WatchMark {
        if let mark = marks[videoId] { return mark }
        let mark = WatchMark()
        mark.update(latest[videoId])
        marks[videoId] = mark
        return mark
    }

    /// Started but not finished, most recent first; Bible chapters live in the Bible tab.
    var continueWatching: [WatchState] { ordered.filter { $0.canResume && !$0.video.isBible } }
    /// Everything watched or started, without Bible chapters.
    var history: [WatchState] { ordered.filter { !$0.video.isBible } }

    func resumePositionMs(_ videoId: String) -> Int64 {
        guard let s = states[videoId], s.canResume else { return 0 }
        return s.positionMs
    }

    /// Under 5 s nothing is worth resuming; within the last 5 % (or 20 s) the video counts as
    /// finished. A Bible chapter once heard stays heard.
    func save(_ video: Video, positionMs: Int64, durationMs: Int64) {
        guard durationMs > 0 else { return }
        if video.isBible, states[video.id]?.finished == true { return }
        let finished = Double(positionMs) >= Double(durationMs) * 0.95 || durationMs - positionMs < 20_000
        if !finished, positionMs < 5_000, states[video.id] == nil { return }
        upsert(video, finished ? 0 : positionMs, durationMs, finished, nowMs())
    }

    /// Marks [video] as heard without playing it; keeps when it was last played.
    func markFinished(_ video: Video) {
        upsert(video, 0, max(video.durationMs, 1), true, states[video.id]?.updatedAt ?? 0)
    }

    private func upsert(_ video: Video, _ position: Int64, _ duration: Int64, _ finished: Bool, _ at: Int64) {
        let entry = WatchState(video: video, positionMs: position, durationMs: duration, finished: finished, updatedAt: at)
        apply([entry] + ordered.filter { $0.video.id != video.id })
        file.write(ordered)
    }

    func remove(_ videoId: String) {
        apply(ordered.filter { $0.video.id != videoId })
        file.write(ordered)
    }

    func clearHistory() {
        apply([])
        file.write([])
    }
}

@MainActor
@Observable
final class FavoritesStore {
    private struct Entry: Codable { let video: Video; let addedAt: Int64 }
    private(set) var favorites: [Video] = []
    private(set) var ids: Set<String> = []
    private var entries: [Entry] = []
    private let file = JSONFile<[Entry]>("favorites.json")

    init() {
        entries = (file.read() ?? []).sorted { $0.addedAt > $1.addedAt }
        publish()
    }

    private func publish() {
        favorites = entries.map(\.video)
        ids = Set(favorites.map(\.id))
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    func toggle(_ video: Video) {
        if ids.contains(video.id) { entries.removeAll { $0.video.id == video.id } }
        else { entries.insert(Entry(video: video, addedAt: nowMs()), at: 0) }
        publish()
        file.write(entries)
    }
}

/// How far the person is through the Bible, from the saved chapter positions.
enum BibleProgress {
    /// The chapter to continue with in [chapters] and where in it: the one listened to last if it
    /// isn't finished; after a finished one, the next chapter not heard yet. Nil when all are heard.
    static func next(_ states: [String: WatchState], _ chapters: [BibleChapter]) -> (BibleChapter, Int64)? {
        func heard(_ c: BibleChapter) -> Bool { states[c.id]?.finished == true }
        func at(_ c: BibleChapter) -> (BibleChapter, Int64) {
            (c, states[c.id].flatMap { $0.canResume ? $0.positionMs : nil } ?? 0)
        }
        if chapters.isEmpty || chapters.allSatisfy(heard) { return nil }
        var index: [String: Int] = [:]
        for (i, c) in chapters.enumerated() { index[c.id] = i }
        guard let last = states.values.filter({ index[$0.video.id] != nil }).max(by: { $0.updatedAt < $1.updatedAt }) else {
            return at(chapters[0])
        }
        let i = index[last.video.id]!
        if !last.finished { return at(chapters[i]) }
        if let after = chapters.dropFirst(i + 1).first(where: { !heard($0) }) { return at(after) }
        return at(chapters.first { !heard($0) }!)
    }

    static func heard(_ states: [String: WatchState], _ chapters: [BibleChapter]) -> Int {
        chapters.filter { states[$0.id]?.finished == true }.count
    }

    static func heardSince(_ states: [String: WatchState], _ chapters: [BibleChapter], _ since: Int64) -> Int {
        chapters.filter { c in states[c.id].map { $0.finished && $0.updatedAt >= since } == true }.count
    }
}

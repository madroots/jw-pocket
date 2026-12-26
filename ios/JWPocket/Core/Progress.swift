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

    /// What [load] found.
    enum Loaded {
        case missing
        /// There, but it couldn't be read just now (locked, an I/O error): it may well be fine later.
        case unreadable
        /// Read, but not understood (damaged, or from another version).
        case broken
        case value(T)
    }

    /// Unlike read(), tells a missing file from one that couldn't be read or decoded.
    func load() -> Loaded {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { return .broken }
        return .value(value)
    }

    /// Keeps a file that can't be decoded as "<name>.broken-<time>" (never replacing an older one).
    func setAside() {
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("broken-\(nowMs())"))
    }

    #if DEBUG
    /// Screenshots: writes at once (the stores read it right after), or removes the file (nil).
    func replaceNow(_ value: T?) {
        if let value, let data = try? JSONEncoder().encode(value) { try? data.write(to: url, options: .atomic) } else { try? FileManager.default.removeItem(at: url) }
    }
    #endif

    /// Encodes and writes [value] on the file's own queue, in the order of the calls.
    func write(_ value: T) {
        let url = self.url
        queue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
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

/// What [ProgressStore.markNotHeard] changed, to put back.
struct NotHeard {
    let mark: RunChapter?
    let rows: [WatchState]
}

/// Resume positions and watched marks, newest first (the Android app keeps them in a database).
/// What is played also goes into [history] (by day, kept); Bible chapters heard to the end count in
/// the current reading run ([runs]).
@MainActor
@Observable
final class ProgressStore {
    private(set) var states: [String: WatchState] = [:]
    /// Newest first.
    private(set) var ordered: [WatchState] = []
    private static let file = JSONFile<[WatchState]>("progress.json")
    private let runs: RunsStore
    private let history: HistoryStore
    /// Thumbnails' marks, and an unobserved copy of [states] to fill new ones from.
    @ObservationIgnored private var marks: [String: WatchMark] = [:]
    @ObservationIgnored private var latest: [String: WatchState] = [:]
    /// The spot (position, finished) last put in History for each video since the app started.
    @ObservationIgnored private var recorded: [String: Spot] = [:]
    private struct Spot: Equatable { let position: Int64; let finished: Bool }

    /// What progress.json holds, for the stores filled from it once (runs, History).
    static func load() -> [WatchState] { file.read() ?? [] }

    init(_ saved: [WatchState], runs: RunsStore, history: HistoryStore) {
        self.runs = runs
        self.history = history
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

    func resumePositionMs(_ videoId: String) -> Int64 {
        guard let s = states[videoId], s.canResume else { return 0 }
        return s.positionMs
    }

    /// Under 5 s nothing is worth resuming; within the last 5 % (or 20 s) the video counts as finished.
    /// A Bible chapter heard to the end counts in the current reading run (the first time only, whatever
    /// the language). Once heard to the end in this run in a language, hearing it again in that language
    /// leaves no trace (it doesn't become "started" again; a chapter marked by hand gets the date); each
    /// language keeps its own position. One heard only in an earlier run is heard afresh.
    /// History gets everything played past the first 5 s, hearings again included.
    /// [urgent]: a pause, stop or switch (History saves it at once, not with the next positions).
    func save(_ video: Video, positionMs: Int64, durationMs: Int64, urgent: Bool = false) {
        guard durationMs > 0 else { return }
        let chapter = ChapterRef.of(video)
        let finished = Double(positionMs) >= Double(durationMs) * 0.95 || durationMs - positionMs < 20_000
        let saved = states[video.id]
        // Not when nothing moved (a pause, then the app closing, saves the same spot again, maybe on a later day).
        // At the end the saved state says 0: only the spot recorded last tells a second save from a hearing again.
        let spot = Spot(position: positionMs, finished: finished)
        let moved = recorded[video.id] != spot && (finished || saved == nil || saved?.positionMs != positionMs || saved?.finished == true)
        if moved && (finished || positionMs >= 5_000) {
            recorded[video.id] = spot
            history.record(video, positionMs: positionMs, durationMs: durationMs, finished: finished, urgent: urgent)
        }
        let runsNow = runs.state
        if let chapter, runsNow.currentHeard.contains(chapter.key), saved?.finished == true {
            let byHand = runsNow.current.map { runsNow.marks($0.id)[chapter.key]?.heardAt == nil } ?? false
            if finished && byHand {
                // Heard after being marked by hand: now it has a date and is the last one listened to.
                upsert(video, 0, durationMs, true, nowMs())
                runs.record(chapter, heardAt: nowMs())
            }
            return
        }
        // A chapter finished in an earlier run starts over like one never played.
        let known = saved.flatMap { chapter == nil || !$0.finished ? $0 : nil }
        if !finished, positionMs < 5_000, known == nil { return }
        upsert(video, finished ? 0 : positionMs, durationMs, finished, nowMs())
        if finished, let chapter { runs.record(chapter, heardAt: nowMs()) }
    }

    /// Marks [video] as heard without playing it; keeps when it was last played, so it doesn't become
    /// "the last one listened to". A Bible chapter counts in the current run, without a date.
    func markFinished(_ video: Video) {
        upsert(video, 0, max(video.durationMs, 1), true, states[video.id]?.updatedAt ?? 0)
        if let chapter = ChapterRef.of(video) { runs.record(chapter, heardAt: nil) }
    }

    /// [book] [chapter] is not heard in the current run any more, and not finished in any language
    /// either (as if never played to the end; when it was last played stays), so Continue offers it
    /// again. Returns what changed, for [restore].
    func markNotHeard(_ book: Int, _ chapter: Int) -> NotHeard {
        let mark = runs.unmark(book, chapter)
        let rows = ordered.filter { s in s.finished && ChapterRef.of(s.video).map { $0.book == book && $0.chapter == chapter } == true }
        let ids = Set(rows.map(\.video.id))
        apply(ordered.map { s in
            ids.contains(s.video.id) ? WatchState(video: s.video, positionMs: 0, durationMs: s.durationMs, finished: false, updatedAt: s.updatedAt) : s
        })
        Self.file.write(ordered)
        return NotHeard(mark: mark, rows: rows)
    }

    func restore(_ notHeard: NotHeard) {
        runs.restoreChapter(notHeard.mark)
        // Only rows nobody played since (a newer position stays).
        let rows = notHeard.rows.filter { states[$0.video.id]?.updatedAt == $0.updatedAt }
        let ids = Set(rows.map(\.video.id))
        apply(rows + ordered.filter { !ids.contains($0.video.id) })
        Self.file.write(ordered)
    }

    private func upsert(_ video: Video, _ position: Int64, _ duration: Int64, _ finished: Bool, _ at: Int64) {
        let entry = WatchState(video: video, positionMs: position, durationMs: duration, finished: finished, updatedAt: at)
        apply([entry] + ordered.filter { $0.video.id != video.id })
        Self.file.write(ordered)
    }

    /// Forgets the position and the watched mark: the video leaves Continue Watching (History is separate).
    func remove(_ videoId: String) {
        apply(ordered.filter { $0.video.id != videoId })
        Self.file.write(ordered)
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

/// How far the person is through the Bible: positions from the saved progress, heard chapters from the current reading run.
enum BibleProgress {
    /// The chapter to continue with in [chapters] (a book, or the whole Bible, in one language) and where
    /// in it: the one listened to last if it isn't finished; after a finished one, the next chapter not
    /// [heard] yet in the current run. Nil when every chapter is heard. Positions are kept per language;
    /// [heard] ([RunsState.currentHeard]) counts a chapter in any language.
    static func next(_ states: [String: WatchState], _ chapters: [BibleChapter], _ heard: Set<Int>) -> (BibleChapter, Int64)? {
        func isHeard(_ c: BibleChapter) -> Bool { heard.contains(c.key) }
        func at(_ c: BibleChapter) -> (BibleChapter, Int64) {
            (c, states[c.id].flatMap { $0.canResume ? $0.positionMs : nil } ?? 0)
        }
        if chapters.isEmpty || chapters.allSatisfy(isHeard) { return nil }
        var index: [String: Int] = [:]
        for (i, c) in chapters.enumerated() { index[c.id] = i }
        guard let last = states.values.filter({ index[$0.video.id] != nil }).max(by: { $0.updatedAt < $1.updatedAt }) else {
            return at(chapters.first { !isHeard($0) } ?? chapters[0])
        }
        let i = index[last.video.id]!
        if !last.finished && !isHeard(chapters[i]) { return at(chapters[i]) }
        if let after = chapters.dropFirst(i + 1).first(where: { !isHeard($0) }) { return at(after) }
        return at(chapters.first { !isHeard($0) }!)
    }
}

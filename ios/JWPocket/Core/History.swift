import Foundation
import Observation

/// A local date as yyyyMMdd (20261225): History's days. Always the Gregorian calendar.
enum HistoryDay {
    /// The Gregorian calendar in the phone's time zone now (made once: dates are counted often).
    private static let calendar = Calendar(identifier: .gregorian)

    static func of(_ ms: Int64) -> Int {
        var cal = calendar
        cal.timeZone = TimeZone.current
        let d = cal.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return (d.year ?? 0) * 10_000 + (d.month ?? 0) * 100 + (d.day ?? 0)
    }

    /// The day before [day].
    static func before(_ day: Int) -> Int {
        let cal = Calendar(identifier: .gregorian)
        return of(Int64((cal.date(byAdding: .day, value: -1, to: date(day)) ?? date(day)).timeIntervalSince1970 * 1000))
    }

    /// Noon of [day], for showing it.
    static func date(_ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: day / 10_000, month: day / 100 % 100, day: day % 100, hour: 12)) ?? Date()
    }
}

/// Something played on [day]: how far it got that day ([state]: position, or played to the end).
struct HistoryEntry: Identifiable, Hashable {
    let day: Int
    let state: WatchState
    var video: Video { state.video }
    var id: String { "\(day)-\(state.video.id)" }
}

/// Everything played (Bible chapters, videos, audio), by day, newest first. Each thing has one entry a
/// day, with where it stopped that day. Entries stay until the person clears History (or removes one);
/// resume points ([ProgressStore]) and reading runs are separate and stay. Saved in history.json.
@MainActor
@Observable
final class HistoryStore {
    private struct Row: Codable { let v: String; let d: Int; let p: Int64; let l: Int64; let f: Bool; let u: Int64 }
    private struct Saved: Codable { var videos: [String: Video]; var rows: [Row] }

    /// Newest first. Read by the History screen only (it changes while something plays).
    private(set) var entries: [HistoryEntry] = []
    /// Videos and audio played, each once, newest first (no Bible chapters): Library's Recently played.
    /// Changes only when that list does, not with every position.
    private(set) var recentVideos: [Video] = []
    private let file = JSONFile<Saved>("history.json")
    @ObservationIgnored private var pendingWrite: DispatchWorkItem?
    private static let recentLimit = 20

    /// False when history.json was there but couldn't be read: nothing is written over it this time.
    @ObservationIgnored private var writable = true

    /// [progress]: what was saved before History existed; the first time, it fills History.
    init(progress: [WatchState]) {
        let loaded = file.load()
        switch loaded {
        case .value(let saved):
            entries = saved.rows.compactMap { row in
                saved.videos[row.v].map { HistoryEntry(day: row.d, state: WatchState(video: $0, positionMs: row.p, durationMs: row.l, finished: row.f, updatedAt: row.u)) }
            }
            .sorted { $0.state.updatedAt > $1.state.updatedAt }
        case .unreadable:
            writable = false
        case .missing, .broken:
            // A history.json that can't be decoded is kept aside, never overwritten.
            if case .broken = loaded { file.setAside() }
            // As the app records: played to the end, or past the first 5 s.
            entries = progress.filter { $0.updatedAt > 0 && ($0.finished || $0.positionMs >= 5_000) }.map { s in
                HistoryEntry(day: HistoryDay.of(s.updatedAt), state: WatchState(video: s.video, positionMs: s.finished ? s.durationMs : s.positionMs,
                                                                               durationMs: s.durationMs, finished: s.finished, updatedAt: s.updatedAt))
            }
            .sorted { $0.state.updatedAt > $1.state.updatedAt }
            // Saved even when empty, so the progress fills History only once.
            write()
        }
        updateRecent()
    }

    private func updateRecent() {
        var seen = Set<String>()
        var list: [Video] = []
        for entry in entries where !entry.video.isBible && seen.insert(entry.video.id).inserted {
            list.append(entry.video)
            if list.count == Self.recentLimit { break }
        }
        if list.map(\.id) != recentVideos.map(\.id) { recentVideos = list }
    }

    /// Saves soon: [urgent] changes (a new entry, played to the end, removed) within a second; a position
    /// that moved on (every few seconds while something plays) within half a minute, with the ones after it.
    /// Going to the background saves at once.
    private func changed(urgent: Bool = true) {
        updateRecent()
        if pendingWrite != nil && !urgent { return }
        pendingWrite?.cancel()
        let write = DispatchWorkItem { [weak self] in self?.write() }
        pendingWrite = write
        DispatchQueue.main.asyncAfter(deadline: .now() + (urgent ? 1 : 30), execute: write)
    }

    /// Writes what is waiting now (when the app goes to the background).
    func flush() {
        if pendingWrite != nil { write() }
    }

    private func write() {
        pendingWrite?.cancel()
        pendingWrite = nil
        guard writable else { return }
        var videos: [String: Video] = [:]
        let rows = entries.map { e -> Row in
            // Newest first: each video is kept as it was played last (its links and title then).
            if videos[e.video.id] == nil { videos[e.video.id] = e.video }
            return Row(v: e.video.id, d: e.day, p: e.state.positionMs, l: e.state.durationMs, f: e.state.finished, u: e.state.updatedAt)
        }
        file.write(Saved(videos: videos, rows: rows))
    }

    /// [video] played to [positionMs] at [at]: today's entry for it now says so. Once played to the end
    /// on a day, the day's entry stays "to the end" (hearing the start again that day doesn't undo it).
    /// [urgent]: a pause or stop, saved within a second (the app may be suspended soon after).
    func record(_ video: Video, positionMs: Int64, durationMs: Int64, finished: Bool, urgent: Bool = false, at: Int64 = nowMs()) {
        let day = HistoryDay.of(at)
        let old = entries.firstIndex { $0.day == day && $0.video.id == video.id }
        let wasEnded = old.map { entries[$0].state.finished } ?? false
        if let old { entries.remove(at: old) }
        let entry = HistoryEntry(day: day, state: WatchState(video: video, positionMs: finished ? durationMs : positionMs,
                                                            durationMs: durationMs, finished: finished || wasEnded, updatedAt: at))
        entries.insert(entry, at: entries.firstIndex { $0.state.updatedAt <= at } ?? entries.endIndex)
        changed(urgent: urgent || old == nil || (finished && !wasEnded))
    }

    /// Takes [videoId] out of History, every day.
    func remove(_ videoId: String) {
        entries.removeAll { $0.video.id == videoId }
        changed()
    }

    /// Takes one day's entry out of History.
    func remove(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        changed()
    }

    func clear() {
        entries = []
        changed()
    }

    /// Takes every Bible chapter out of History; videos and audio stay.
    func clearBible() {
        entries.removeAll { $0.video.isBible }
        changed()
    }

    #if DEBUG
    /// Screenshots only.
    func loadDemo(_ chapters: [BibleChapter]) {
        let now = nowMs()
        for (i, c) in chapters.prefix(8).enumerated() {
            let at = now - Int64(i) * 9 * 3_600_000
            record(c.video, positionMs: i == 0 ? c.video.durationMs / 3 : c.video.durationMs, durationMs: max(c.video.durationMs, 1), finished: i != 0, at: at)
        }
    }
    #endif
}

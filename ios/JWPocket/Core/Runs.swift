import Foundation
import Observation

/// A chapter's place in the Bible, whatever the language: book * 1000 + chapter.
enum RunKey {
    static func of(_ book: Int, _ chapter: Int) -> Int { book * 1000 + chapter }
}

extension BibleChapter {
    /// Its place, the same in every language.
    var key: Int { RunKey.of(book, chapter) }
}

/// A Bible chapter's video: its language, book and chapter (from "bible:<language>:<book>:<chapter>").
struct ChapterRef: Hashable {
    let language: String
    let book: Int
    let chapter: Int
    var key: Int { RunKey.of(book, chapter) }

    static func of(_ video: Video) -> ChapterRef? { video.isBible ? of(video.id) : nil }

    static func of(_ videoId: String) -> ChapterRef? {
        guard videoId.hasPrefix(Video.biblePrefix) else { return nil }
        let parts = videoId.dropFirst(Video.biblePrefix.count).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 3, let book = Int(parts[1]), let chapter = Int(parts[2]) else { return nil }
        return ChapterRef(language: String(parts[0]), book: book, chapter: chapter)
    }
}

/// The six colours a run can have: JW Library's highlight colours.
enum RunColors {
    /// RGB: yellow, green, blue, pink, orange, purple.
    static let rgb: [UInt32] = [0xFAD929, 0x81BD4F, 0x5EB4EF, 0xDB5D8D, 0xFF862E, 0x7B57A7]
    static let count = 6
    /// The first run's colour (made by the app, or from progress heard before runs existed).
    static let first = 2

    static func valid(_ index: Int) -> Int { (0..<count).contains(index) ? index : first }
}

/// One time through the Bible. The run without [endedAt] is the current one.
struct ReadingRun: Codable, Hashable, Identifiable {
    let id: Int64
    var name: String
    var color: Int
    let startedAt: Int64
    var endedAt: Int64?

    var isCurrent: Bool { endedAt == nil }
}

/// When a chapter was heard in a run ([heardAt] nil = marked by hand) and in which language.
struct RunMark: Codable, Hashable {
    let heardAt: Int64?
    let language: String

    /// What to keep when a chapter is heard (again) in a run: the first time counts, whatever the
    /// language. A chapter marked by hand gets the date of a real hearing. Nil = nothing changes.
    static func merge(_ old: RunMark?, _ heardAt: Int64?, _ language: String) -> RunMark? {
        if old == nil { return RunMark(heardAt: heardAt, language: language) }
        if old?.heardAt == nil, heardAt != nil { return RunMark(heardAt: heardAt, language: language) }
        return nil
    }
}

/// Every run and what was heard in each: the Bible tab, the Runs sheet and the chapter menu read it.
struct RunsState: Equatable {
    /// Chapters in the Bible, Genesis 1 to Revelation 22.
    static let totalChapters = 1189
    static let empty = RunsState(runs: [], marks: [:])

    /// Oldest first.
    let runs: [ReadingRun]
    private let allMarks: [Int64: [Int: RunMark]]
    /// The run chapters count toward now; nil before the first chapter is ever heard.
    let current: ReadingRun?
    /// Chapters heard in the current run.
    let currentHeard: Set<Int>
    /// Chapters heard (with a date) in each calendar year, in any run, and on how many days.
    private let byYear: [Int: Set<Int>]
    private let daysByYear: [Int: Int]

    init(runs: [ReadingRun], marks: [Int64: [Int: RunMark]]) {
        let sorted = runs.sorted { $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id < $1.id }
        let now = sorted.last { $0.isCurrent }
        self.runs = sorted
        allMarks = marks
        current = now
        currentHeard = now.map { Set((marks[$0.id] ?? [:]).keys) } ?? []
        // Counted once here (runs change rarely), not on every redraw of a year view.
        var years: [Int: Set<Int>] = [:]
        var days: [Int: Set<Int>] = [:]
        for run in marks.values {
            for (key, mark) in run {
                guard let at = mark.heardAt else { continue }
                let day = HistoryDay.of(at)
                years[day / 10_000, default: []].insert(key)
                days[day / 10_000, default: []].insert(day)
            }
        }
        byYear = years
        daysByYear = days.mapValues(\.count)
    }

    /// Ended runs, newest first.
    var past: [ReadingRun] { runs.filter { !$0.isCurrent }.reversed() }

    func run(_ id: Int64) -> ReadingRun? { runs.first { $0.id == id } }
    func marks(_ runId: Int64) -> [Int: RunMark] { allMarks[runId] ?? [:] }
    func count(_ runId: Int64) -> Int { allMarks[runId]?.count ?? 0 }
    func isComplete(_ runId: Int64) -> Bool { count(runId) >= Self.totalChapters }

    /// When the last dated chapter of [runId] was heard; nil if none has a date.
    func lastHeardAt(_ runId: Int64) -> Int64? { marks(runId).values.compactMap(\.heardAt).max() }

    /// Chapters heard (with a date) in [runId] since [since].
    func heardSince(_ runId: Int64, _ since: Int64) -> Int { marks(runId).values.filter { ($0.heardAt ?? .min) >= since }.count }

    /// Calendar years with a chapter heard (with a date) in any run, oldest first.
    func years() -> [Int] { byYear.keys.sorted() }

    /// Days of calendar [year] on which a chapter was heard (with a date), in any run.
    func yearDays(_ year: Int) -> Int { daysByYear[year] ?? 0 }

    /// Chapters heard in calendar [year] in any run, each once. Chapters marked by hand have no date and aren't in any year.
    func yearHeard(_ year: Int) -> Set<Int> { byYear[year] ?? [] }

    /// Every run [key] was heard in, newest run first, with when and in which language.
    func history(_ key: Int) -> [(ReadingRun, RunMark)] {
        runs.reversed().compactMap { run in marks(run.id)[key].map { (run, $0) } }
    }

    /// The colour a new run gets: the first one no run uses yet.
    func nextColor() -> Int { (0..<RunColors.count).first { c in !runs.contains { $0.color == c } } ?? 0 }

    func defaultName(_ year: Int) -> String { RunNames.defaultName(year, runs.map(\.name)) }

    static func yearOf(_ ms: Int64) -> Int { HistoryDay.of(ms) / 10_000 }

    static func == (a: RunsState, b: RunsState) -> Bool { a.runs == b.runs && a.allMarks == b.allMarks }
}

enum RunNames {
    /// Names are short: they sit next to counts and in the look-back bar.
    static let maxLength = 24

    /// "2027", or "2027 (2)" when a run already has that name.
    static func defaultName(_ year: Int, _ existing: [String]) -> String {
        let base = String(year)
        if !existing.contains(base) { return base }
        var n = 2
        while existing.contains("\(base) (\(n))") { n += 1 }
        return "\(base) (\(n))"
    }

    static func clean(_ name: String) -> String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength)) }
}

/// What [RunsStore.startRun] changed, to undo it.
struct StartedRun {
    let runId: Int64
    let previous: ReadingRun?
}

/// What [RunsStore.delete] removed, to undo it: the run and its chapters, and when it was the current
/// run, the run made current instead ([previous], with its chapters as they were then).
struct DeletedRun {
    let run: ReadingRun
    let chapters: [Int: RunMark]
    let previous: ReadingRun?
    let previousChapters: [Int: RunMark]

    /// The run that is current again because the current run was deleted; nil when a past run was deleted.
    var madeCurrent: Int64? { previous?.id }
}

/// A chapter taken out of the current run by [RunsStore.unmark], to put back.
struct RunChapter {
    let runId: Int64
    let key: Int
    let mark: RunMark
}

/// Reading runs: each run counts every Bible chapter once, whatever the language. Runs are started
/// by hand; the very first one is made when the first chapter is heard. Saved in runs.json.
@MainActor
@Observable
final class RunsStore {
    private struct Row: Codable { let run: Int64; let key: Int; let at: Int64?; let lang: String }
    private struct Saved: Codable { var nextId: Int64; var runs: [ReadingRun]; var chapters: [Row] }

    private(set) var state: RunsState = .empty
    @ObservationIgnored private var runs: [ReadingRun] = []
    @ObservationIgnored private var marks: [Int64: [Int: RunMark]] = [:]
    @ObservationIgnored private var nextId: Int64 = 1
    /// The last delete of the current run, while it can still be undone, and every chapter recorded since
    /// (heard again in the run made current too, where it changed nothing): Undo counts them in the restored run.
    @ObservationIgnored private var pending: (deleted: DeletedRun, recorded: [(key: Int, mark: RunMark)])?
    private let file = JSONFile<Saved>("runs.json")
    /// False when runs.json was there but couldn't be read: nothing is written over it this time.
    @ObservationIgnored private var writable = true

    /// [progress]: what was saved before runs existed; the first time, it becomes the first run.
    init(progress: [WatchState], firstRunName: String) {
        let loaded = file.load()
        switch loaded {
        case .value(let saved):
            nextId = saved.nextId
            runs = saved.runs
            for row in saved.chapters { marks[row.run, default: [:]][row.key] = RunMark(heardAt: row.at, language: row.lang) }
        case .unreadable:
            writable = false
        case .missing, .broken:
            // A runs.json that can't be decoded is kept aside, never overwritten.
            if case .broken = loaded { file.setAside() }
            let seed = RunSeed.marks(progress)
            if !seed.isEmpty {
                let run = ReadingRun(id: nextId, name: RunSeed.name(seed, fallback: firstRunName), color: RunColors.first,
                                     startedAt: RunSeed.startedAt(seed, now: nowMs()), endedAt: nil)
                nextId += 1
                runs = [run]
                marks[run.id] = seed
            }
            // Saved even when empty, so the progress becomes a run only once.
            save()
        }
        publish()
    }

    private func publish() { state = RunsState(runs: runs, marks: marks) }

    private func save() {
        guard writable else { return }
        var rows: [Row] = []
        for (run, chapters) in marks { for (key, mark) in chapters { rows.append(Row(run: run, key: key, at: mark.heardAt, lang: mark.language)) } }
        file.write(Saved(nextId: nextId, runs: runs, chapters: rows))
    }

    private func commit() { publish(); save() }

    private func index(_ id: Int64) -> Int? { runs.firstIndex { $0.id == id } }

    /// The current run (the same one [RunsState.current] names); the first one, named after this year, when there is none yet.
    private func currentRun() -> ReadingRun {
        if let current = RunsState(runs: runs, marks: [:]).current { return current }
        let at = nowMs()
        let run = ReadingRun(id: nextId, name: RunNames.defaultName(RunsState.yearOf(at), runs.map(\.name)), color: RunColors.first, startedAt: at, endedAt: nil)
        nextId += 1
        runs.append(run)
        return run
    }

    /// [chapter] was heard to the end ([heardAt]), or marked as heard by hand (nil): it counts in the
    /// current run, once, whatever the language.
    func record(_ chapter: ChapterRef, heardAt: Int64?) {
        pending?.recorded.append((chapter.key, RunMark(heardAt: heardAt, language: chapter.language)))
        let before = runs.count
        let run = currentRun()
        if let mark = RunMark.merge(marks[run.id]?[chapter.key], heardAt, chapter.language) {
            marks[run.id, default: [:]][chapter.key] = mark
        } else if runs.count == before {
            return
        }
        commit()
    }

    /// [book] [chapter] is no longer heard in the current run; returns what it was, for [restoreChapter].
    func unmark(_ book: Int, _ chapter: Int) -> RunChapter? {
        guard let run = state.current, let mark = marks[run.id]?[RunKey.of(book, chapter)] else { return nil }
        marks[run.id]?[RunKey.of(book, chapter)] = nil
        commit()
        return RunChapter(runId: run.id, key: RunKey.of(book, chapter), mark: mark)
    }

    /// Puts back what [unmark] returned (unless its run is gone).
    func restoreChapter(_ row: RunChapter?) {
        guard let row, index(row.runId) != nil else { return }
        marks[row.runId, default: [:]][row.key] = row.mark
        commit()
    }

    /// Ends the current run and starts [name] in [color]: its counter starts at 0.
    func startRun(_ name: String, color: Int) -> StartedRun {
        pending = nil
        let at = nowMs()
        let previous = state.current
        if let previous, let i = index(previous.id) { runs[i].endedAt = at }
        let clean = RunNames.clean(name)
        let run = ReadingRun(id: nextId, name: clean.isEmpty ? RunNames.defaultName(RunsState.yearOf(at), runs.map(\.name)) : clean,
                             color: RunColors.valid(color), startedAt: at, endedAt: nil)
        nextId += 1
        runs.append(run)
        commit()
        return StartedRun(runId: run.id, previous: previous)
    }

    /// Back to before [started]: the new run goes, the previous one is current again. Chapters heard
    /// in the new run meanwhile count in the previous one (where not heard yet). False (nothing changed)
    /// when the new run isn't the current one any more or the one before was deleted meanwhile, or for
    /// the very first run once chapters were heard in it.
    @discardableResult
    func undoStart(_ started: StartedRun) -> Bool {
        guard state.current?.id == started.runId else { return false }
        let added = marks[started.runId] ?? [:]
        if let previous = started.previous {
            // The run before was deleted meanwhile: there is nothing to go back to, the new run stays.
            guard let i = index(previous.id) else { return false }
            pending = nil
            var into = marks[previous.id] ?? [:]
            for (key, mark) in added {
                // Not heard there yet: it counts; marked there by hand: it takes the date it was heard with.
                if let old = into[key] {
                    if old.heardAt == nil, mark.heardAt != nil { into[key] = mark }
                } else {
                    into[key] = mark
                }
            }
            marks[previous.id] = into
            // Current again, as it is now: a rename or recolour made meanwhile stays.
            runs[i].endedAt = previous.endedAt
        } else if !added.isEmpty {
            // The first run: chapters heard in it meanwhile would count nowhere, so it stays.
            return false
        }
        marks[started.runId] = nil
        runs.removeAll { $0.id == started.runId }
        commit()
        return true
    }

    /// Renames and recolours a run (past or current); an empty [name] keeps the old one. Its chapters stay.
    func edit(_ runId: Int64, name: String, color: Int) {
        guard let i = index(runId) else { return }
        let clean = RunNames.clean(name)
        if !clean.isEmpty { runs[i].name = clean }
        runs[i].color = RunColors.valid(color)
        commit()
    }

    /// Deletes [runId] with its heard chapters; History (stored apart) stays. The only run can't be
    /// deleted (nil). Deleting the current run makes the most recent earlier run current again.
    func delete(_ runId: Int64) -> DeletedRun? {
        guard let run = runs.first(where: { $0.id == runId }) else { return nil }
        let others = runs.filter { $0.id != runId }
        guard !others.isEmpty else { return nil }
        let previous = run.isCurrent
            ? others.max { $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id < $1.id }
            : nil
        let deleted = DeletedRun(run: run, chapters: marks[runId] ?? [:], previous: previous,
                                 previousChapters: previous.flatMap { marks[$0.id] } ?? [:])
        if let previous, let i = index(previous.id) { runs[i].endedAt = nil }
        marks[runId] = nil
        runs.removeAll { $0.id == runId }
        if previous != nil { pending = (deleted: deleted, recorded: []) } else { pending = nil }
        commit()
        return deleted
    }

    /// Back to before [deleted]: the run returns with its name, colour and chapters. A deleted current
    /// run is current again, and chapters heard meanwhile (they counted in the run made current) count
    /// in it. False (nothing changed) when it is back already, or when the current run changed meanwhile.
    @discardableResult
    func undoDelete(_ deleted: DeletedRun) -> Bool {
        guard index(deleted.run.id) == nil else { return false }
        let logged = pending.flatMap { $0.deleted.run.id == deleted.run.id ? $0.recorded : nil } ?? []
        var meanwhile: [(key: Int, mark: RunMark)] = []
        if let previous = deleted.previous {
            guard state.current?.id == previous.id, let i = index(previous.id) else { return false }
            pending = nil
            // Ended again, as it was: a rename or recolour made meanwhile stays.
            runs[i].endedAt = previous.endedAt
            var now = marks[previous.id] ?? [:]
            for (key, mark) in now where deleted.previousChapters[key] != mark {
                meanwhile.append((key, mark))
                now[key] = deleted.previousChapters[key]
            }
            marks[previous.id] = now
        }
        runs.append(deleted.run)
        var chapters = deleted.chapters
        for (key, mark) in meanwhile + logged {
            if let merged = RunMark.merge(chapters[key], mark.heardAt, mark.language) { chapters[key] = merged }
        }
        marks[deleted.run.id] = chapters
        commit()
        return true
    }

    #if DEBUG
    /// Screenshots only: a finished-looking earlier run and a current one, with dates.
    func loadDemo() {
        let counts = [50, 40, 27, 36, 34, 24, 21, 4, 31, 24, 22, 25, 29, 36, 10, 13, 10, 42, 150, 31, 12, 8, 66, 52, 5, 48, 12, 14, 3, 9, 1, 4, 7, 3, 3, 3, 2,
                      14, 4, 28, 16, 24, 21, 28, 16, 16, 13, 6, 6, 4, 4, 5, 3, 6, 4, 3, 1, 13, 5, 5, 3, 5, 1, 1, 1, 22]
        var keys: [Int] = []
        for (i, n) in counts.enumerated() { for c in 1...n { keys.append(RunKey.of(i + 1, c)) } }
        let day: Int64 = 86_400_000
        let now = nowMs()
        let year = RunsState.yearOf(now)
        let startNow = Int64(Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: 1, day: 3))!.timeIntervalSince1970 * 1000)
        let startPast = startNow - 362 * day
        runs = [
            ReadingRun(id: 1, name: String(year - 1), color: 1, startedAt: startPast, endedAt: startNow - day),
            ReadingRun(id: 2, name: String(year), color: RunColors.first, startedAt: startNow, endedAt: nil),
        ]
        marks = [1: [:], 2: [:]]
        for (i, key) in keys.prefix(1012).enumerated() { marks[1]![key] = RunMark(heardAt: startPast + Int64(i) * day / 3, language: "E") }
        let span = max(now - startNow, day)
        for (i, key) in keys.prefix(436).enumerated() { marks[2]![key] = RunMark(heardAt: startNow + span * Int64(i) / 436, language: "E") }
        nextId = 3
        commit()
    }
    #endif
}

/// Reading runs from the progress saved before runs existed: every heard Bible chapter, once whatever
/// the language, with the earliest date it was heard. Chapters marked by hand without ever being
/// played were saved without a time (0) and stay undated.
enum RunSeed {
    static func marks(_ progress: [WatchState]) -> [Int: RunMark] {
        var out: [Int: RunMark] = [:]
        for state in progress where state.finished {
            guard let ref = ChapterRef.of(state.video) else { continue }
            let mark = RunMark(heardAt: state.updatedAt > 0 ? state.updatedAt : nil, language: ref.language)
            guard let old = out[ref.key] else { out[ref.key] = mark; continue }
            switch (old.heardAt, mark.heardAt) {
            case (nil, .some(_)): out[ref.key] = mark
            case let (.some(a), .some(b)) where b < a: out[ref.key] = mark
            case (nil, nil) where mark.language < old.language: out[ref.key] = mark
            default: break
            }
        }
        return out
    }

    /// Named after the year of the oldest date; [fallback] ("My first run") when nothing has a date.
    static func name(_ marks: [Int: RunMark], fallback: String) -> String {
        marks.values.compactMap(\.heardAt).min().map { String(RunsState.yearOf($0)) } ?? fallback
    }

    /// Started when the oldest chapter was heard; without dates, now.
    static func startedAt(_ marks: [Int: RunMark], now: Int64) -> Int64 { marks.values.compactMap(\.heardAt).min() ?? now }
}

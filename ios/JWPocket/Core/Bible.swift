import Foundation
import Observation

/// Where a verse starts in a chapter's audio.
struct VerseMark: Hashable { let verse: Int; let startMs: Int64 }

/// One chapter read aloud, played as a [video] (so progress, downloads and the player work as for any video).
final class BibleChapter: Identifiable, Hashable {
    let language: String
    let book: Int
    let chapter: Int
    let bookName: String
    let video: Video
    let verses: [VerseMark]

    init(language: String, book: Int, chapter: Int, bookName: String, video: Video, verses: [VerseMark]) {
        self.language = language; self.book = book; self.chapter = chapter
        self.bookName = bookName; self.video = video; self.verses = verses
    }

    var id: String { video.id }
    var verseCount: Int { verses.map(\.verse).max() ?? 0 }

    /// The verse being read at [positionMs] (the introduction belongs to the first verse).
    func verseAt(_ positionMs: Int64) -> Int {
        verses.last { $0.startMs <= positionMs }?.verse ?? verses.first?.verse ?? 1
    }

    /// The verse read after [verse] (the audio sometimes reads two together).
    func nextVerse(_ verse: Int) -> Int? { verses.first { $0.verse > verse }?.verse }
    func startOf(_ verse: Int) -> Int64? { verses.first { $0.verse == verse }?.startMs }

    static func == (a: BibleChapter, b: BibleChapter) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

final class BibleBook: Identifiable, Hashable {
    let number: Int
    let name: String
    let chapters: [BibleChapter]
    init(number: Int, name: String, chapters: [BibleChapter]) { self.number = number; self.name = name; self.chapters = chapters }

    var id: Int { number }
    /// Genesis to Malachi; the rest are the Christian Greek Scriptures.
    var hebrewAramaic: Bool { number <= 39 }
    var durationMs: Int64 { chapters.reduce(0) { $0 + $1.video.durationMs } }
    var sizeBytes: Int64 { chapters.reduce(0) { $0 + ($1.video.files?.first?.filesize ?? 0) } }

    static func == (a: BibleBook, b: BibleBook) -> Bool { a.number == b.number && a.name == b.name }
    func hash(into h: inout Hasher) { h.combine(number) }
}

/// The Bible read aloud (New World Translation): chapters with verse timings from jw.org's
/// publication media, and the words from the Bible's EPUB, downloaded once per language.
@MainActor
@Observable
final class BibleRepository {
    static let category = "bible"
    private static let bookIntroductions = "BibleBooks"
    /// The audio list is fetched again after a month (links can move).
    private static let refreshMs: Int64 = 30 * 24 * 60 * 60_000

    private let api: MediatorAPI
    private let dir: URL
    private(set) var books: [String: [BibleBook]] = [:]
    @ObservationIgnored private var chapters: [String: BibleChapter] = [:]
    @ObservationIgnored private var texts: [String: BibleText] = [:]
    @ObservationIgnored private var loading: [String: Task<[BibleBook]?, Never>] = [:]
    /// Language whose text is being downloaded, or nil.
    private(set) var textDownloading: String?
    /// Bumped when a text arrives, so open players re-read the verses.
    private(set) var textVersion = 0

    /// [dir] holds the downloaded EPUBs (the app keeps it out of backups).
    init(api: MediatorAPI, dir: URL) {
        self.api = api
        self.dir = dir
    }

    /// The 66 books in [language]; nil when neither a saved copy nor the network has them.
    func load(_ language: String) async -> [BibleBook]? {
        if let b = books[language] { return b }
        if let running = loading[language] {
            // Joined a load already running: the books are kept whichever caller resumes first.
            let result = await running.value
            keep(language, result)
            return result
        }
        let api = self.api
        let task = Task { () -> [BibleBook]? in
            let age = api.bibleAudioAge(language)
            var response: PubMediaResponse? = nil
            if age == nil || age! > Self.refreshMs { response = await api.bibleAudio(language, fresh: true) }
            if response == nil { response = await api.bibleAudio(language, fresh: false) }
            guard let files = response?.files[language]?["MP3"], !files.isEmpty else { return nil }
            let list = files.compactMap { Self.toChapter(language, $0) }
            let grouped = Dictionary(grouping: list, by: \.book)
            return grouped.keys.sorted().map { n in
                let cs = grouped[n]!.sorted { $0.chapter < $1.chapter }
                return BibleBook(number: n, name: cs[0].bookName, chapters: cs)
            }
        }
        loading[language] = task
        let result = await task.value
        loading[language] = nil
        keep(language, result)
        return result
    }

    private func keep(_ language: String, _ result: [BibleBook]?) {
        guard let result, books[language] == nil else { return }
        books[language] = result
        for b in result { for c in b.chapters { chapters[c.id] = c } }
    }

    func loadedBooks(_ language: String) -> [BibleBook]? { books[language] }
    func chapter(_ videoId: String) -> BibleChapter? { chapters[videoId] }

    func chapterOf(_ video: Video) async -> BibleChapter? {
        guard video.isBible else { return nil }
        if let c = chapters[video.id] { return c }
        let language = String(video.id.dropFirst(Video.biblePrefix.count).split(separator: ":").first ?? "")
        _ = await load(language)
        return chapters[video.id]
    }

    /// Every chapter in reading order, Genesis 1 to Revelation 22.
    func allChapters(_ language: String) -> [BibleChapter] { (books[language] ?? []).flatMap(\.chapters) }

    /// jw.org's introduction video for [book] in [language] (pub-nwtsv_10 = Genesis, _20 = Exodus …).
    func introduction(_ language: String, _ book: Int) async -> Video? {
        let key = "pub-nwtsv_\(book * 10)_VIDEO"
        var row = await api.category(language, Self.bookIntroductions, fresh: false)
        if row == nil { row = await api.category(language, Self.bookIntroductions, fresh: true) }
        return row?.media?.first { $0.languageAgnosticNaturalKey == key }
    }

    private nonisolated static func toChapter(_ language: String, _ file: PubMediaFile) -> BibleChapter? {
        guard let book = file.booknum, let chapter = file.track, let url = file.file?.url, !url.isEmpty else { return nil }
        let title = (file.title ?? "").replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "\u{00A0}", with: " ")
        var bookName = title
        if let r = title.range(of: " - ", options: .backwards) { bookName = String(title[..<r.lowerBound]) }
        bookName = bookName.trimmingCharacters(in: .whitespaces)
        if bookName.isEmpty { bookName = "\(book)" }
        let video = Video(
            naturalKey: "\(Video.biblePrefix)\(language):\(book):\(chapter)",
            languageAgnosticNaturalKey: "\(Video.biblePrefix)\(book):\(chapter)",
            primaryCategory: category,
            title: "\(bookName) \(chapter)",
            duration: file.duration,
            files: [MediaFile(progressiveDownloadURL: url, label: Video.audioQuality, filesize: file.filesize, subtitles: nil, mimetype: file.mimetype ?? "audio/mpeg")]
        )
        let verses = (file.markers?.markers ?? []).compactMap { m -> VerseMark? in
            guard let v = m.verseNumber, v > 0, let ms = parseTime(m.startTime ?? "") else { return nil }
            return VerseMark(verse: v, startMs: ms)
        }.sorted { $0.startMs < $1.startMs }
        return BibleChapter(language: language, book: book, chapter: chapter, bookName: bookName, video: video, verses: verses)
    }

    /// "00:01:02.345" -> 62345
    nonisolated static func parseTime(_ value: String) -> Int64? {
        let parts = value.split(separator: ":")
        guard parts.count == 3, let h = Int64(parts[0]), let m = Int64(parts[1]), let s = Double(parts[2]) else { return nil }
        return (h * 3600 + m * 60) * 1000 + Int64(s * 1000)
    }

    /// (book, chapter) of a Bible chapter's video id ("bible:<language>:<book>:<chapter>").
    nonisolated static func bookAndChapter(_ videoId: String) -> (Int, Int)? {
        guard videoId.hasPrefix(Video.biblePrefix) else { return nil }
        let parts = videoId.dropFirst(Video.biblePrefix.count).split(separator: ":")
        guard parts.count == 3, let b = Int(parts[1]), let c = Int(parts[2]) else { return nil }
        return (b, c)
    }

    nonisolated static func language(of video: Video) -> String {
        String(video.id.dropFirst(Video.biblePrefix.count).split(separator: ":").first ?? "")
    }

    // MARK: The words

    private func epub(_ language: String) -> URL { dir.appendingPathComponent("nwt_\(language).epub") }

    func hasText(_ language: String) -> Bool { FileManager.default.fileExists(atPath: epub(language).path) }

    func textSize(_ language: String) async -> Int64? { await api.bibleEpub(language)?.filesize }

    /// Downloads the Bible's text for [language] (once); false when it couldn't.
    func downloadText(_ language: String) async -> Bool {
        if hasText(language) { return true }
        textDownloading = language
        defer { textDownloading = nil; textVersion += 1 }
        guard let url = await api.bibleEpub(language)?.file?.url else { return false }
        return await api.download(url, to: epub(language))
    }

    /// Verse number -> words of [chapter], or nil while the text isn't downloaded.
    func verseText(_ chapter: BibleChapter) async -> [Int: String]? {
        guard hasText(chapter.language) else { return nil }
        let text: BibleText
        if let t = texts[chapter.language] { text = t }
        else {
            guard let t = BibleText(url: epub(chapter.language)) else { return nil }
            texts[chapter.language] = t
            text = t
        }
        let book = chapter.book, number = chapter.chapter
        let verses = await Task.detached(priority: .userInitiated) { text.verses(book: book, chapter: number) }.value
        return verses.isEmpty ? nil : verses
    }
}

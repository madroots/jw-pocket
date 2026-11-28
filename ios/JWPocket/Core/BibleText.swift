import Foundation

/// The verses of the Bible's EPUB as published on jw.org, to show the words while a chapter is
/// read aloud. biblebooknav.xhtml links each book to its chapter list; each verse starts with an
/// empty <span id="chapter<c>_verse<v>">. A chapter may run over several files.
final class BibleText: @unchecked Sendable {
    private let zip: ZipReader
    private let root: String
    private let lock = NSLock()
    private lazy var spine: [String] = readSpine()
    private lazy var position: [String: Int] = Dictionary(spine.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    private lazy var books: [String] = matches(Self.bookLink, in: zip.text(root + "biblebooknav.xhtml") ?? "").map { $0[1] }
    private var chapterFiles: [Int: [Int: String]] = [:]
    private var cache: [String: [Int: String]] = [:]

    /// Files read past a book's last chapter start: enough for the longest chapter.
    private static let lastChapterFiles = 3
    private static let item = try! NSRegularExpression(pattern: "<item\\b[^>]*>")
    private static let itemref = try! NSRegularExpression(pattern: "<itemref\\b[^>]*idref=\"([^\"]+)\"")
    private static let idAttr = try! NSRegularExpression(pattern: "\\bid=\"([^\"]+)\"")
    private static let hrefAttr = try! NSRegularExpression(pattern: "\\bhref=\"([^\"]+)\"")
    private static let bookLink = try! NSRegularExpression(pattern: "<a href=\"([^\"]+)\">")
    private static let chapterLink = try! NSRegularExpression(pattern: "<a[^>]*href=\"([^\"#]+)(?:#[^\"]*)?\"[^>]*>\\s*(\\d+)\\s*</a>")
    private static let verse = try! NSRegularExpression(pattern: "<span id=\"chapter(\\d+)_verse(\\d+)\"></span>")
    private static let end = try! NSRegularExpression(pattern: "<(?:aside|div[^>]*footnote|section[^>]*footnote|/body)")
    private static let noteRef = try! NSRegularExpression(pattern: "<a[^>]*epub:type=\"noteref\"[^>]*>.*?</a>", options: .dotMatchesLineSeparators)
    private static let chapterNumber = try! NSRegularExpression(pattern: "<span class=\"w_ch\">.*?</span>", options: .dotMatchesLineSeparators)
    private static let sup = try! NSRegularExpression(pattern: "<sup>.*?</sup>", options: .dotMatchesLineSeparators)
    private static let tag = try! NSRegularExpression(pattern: "<[^>]+>")
    private static let space = try! NSRegularExpression(pattern: "\\s+")
    private static let entity = try! NSRegularExpression(pattern: "&(#x[0-9a-fA-F]+|#\\d+|[a-zA-Z]+);")

    init?(url: URL) {
        guard let z = ZipReader(url: url) else { return nil }
        zip = z
        if let nav = z.names.first(where: { $0.hasSuffix("biblebooknav.xhtml") }) {
            root = String(nav.dropLast("biblebooknav.xhtml".count))
        } else { root = "" }
    }

    /// Verse number -> its words, for [chapter] of [book].
    func verses(book: Int, chapter: Int) -> [Int: String] {
        lock.lock(); defer { lock.unlock() }
        let key = "\(book):\(chapter)"
        if let c = cache[key] { return c }
        let files = chapterFilesOf(book)
        guard let start = files[chapter], let from = position[start] else { return [:] }
        let to = files[chapter + 1].flatMap { position[$0] } ?? (from + Self.lastChapterFiles)
        let last = min(to, spine.count - 1)
        guard from <= last else { return [:] }
        let text = (from...last).map { zip.text(root + spine[$0]) ?? "" }.joined()
        let result = Self.parse(text, chapter: chapter)
        if cache.count > 12 { cache.removeAll() }
        cache[key] = result
        return result
    }

    private func readSpine() -> [String] {
        guard let opfName = zip.names.first(where: { $0.hasSuffix(".opf") }), let opf = zip.text(opfName) else { return [] }
        var hrefById: [String: String] = [:]
        for m in matches(Self.item, in: opf) {
            let tagText = m[0]
            guard let id = matches(Self.idAttr, in: tagText).first?[1], let href = matches(Self.hrefAttr, in: tagText).first?[1] else { continue }
            hrefById[id] = href
        }
        return matches(Self.itemref, in: opf).compactMap { hrefById[$0[1]] }
    }

    private func chapterFilesOf(_ book: Int) -> [Int: String] {
        if let f = chapterFiles[book] { return f }
        guard book - 1 < books.count, book >= 1 else { return [:] }
        let href = String(books[book - 1].split(separator: "#").first ?? "")
        var result: [Int: String] = [:]
        if !href.hasPrefix("biblechapternav") { result = [1: href] }
        else {
            for m in matches(Self.chapterLink, in: zip.text(root + href) ?? "") {
                if let n = Int(m[2]) { result[n] = m[1] }
            }
        }
        chapterFiles[book] = result
        return result
    }

    /// The verses of [chapter] in [text]; stops where numbering starts over (the next book).
    static func parse(_ text: String, chapter: Int) -> [Int: String] {
        let ns = text as NSString
        var marks: [NSTextCheckingResult] = []
        for m in verse.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard Int(ns.substring(with: m.range(at: 1))) == chapter else { continue }
            if let last = marks.last, Int(ns.substring(with: m.range(at: 2)))! <= Int(ns.substring(with: last.range(at: 2)))! { break }
            marks.append(m)
        }
        var verses: [Int: String] = [:]
        for (i, m) in marks.enumerated() {
            let start = m.range.location + m.range.length
            let stop = i + 1 < marks.count ? marks[i + 1].range.location : ns.length
            var segment = ns.substring(with: NSRange(location: start, length: stop - start))
            for cut in [verse, end] {
                let sns = segment as NSString
                if let f = cut.firstMatch(in: segment, range: NSRange(location: 0, length: sns.length)) {
                    segment = sns.substring(to: f.range.location)
                }
            }
            verses[Int(ns.substring(with: m.range(at: 2)))!] = clean(segment)
        }
        return verses
    }

    private static func clean(_ html: String) -> String {
        var s = html
        for (re, with) in [(noteRef, ""), (chapterNumber, ""), (sup, ""), (tag, " ")] {
            s = re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with)
        }
        s = decode(s)
        s = space.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decode(_ text: String) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in entity.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let e = ns.substring(with: m.range(at: 1))
            var rep: String? = nil
            if e.hasPrefix("#x"), let v = UInt32(e.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
            else if e.hasPrefix("#"), let v = UInt32(e.dropFirst()), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
            else { rep = ["nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"][e] }
            out += rep ?? ns.substring(with: m.range)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}

/// Every match of [re] in [text], each as its groups (0 = whole match).
func matches(_ re: NSRegularExpression, in text: String) -> [[String]] {
    let ns = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
        (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }
}

import Foundation

/// Parts of a series, so Up next after "Part 1" is "Part 2" whatever order the row was in.
/// Works in every language without word lists (same rules as the Android app):
/// titles that differ only in one number are parts of one series, and numbered
/// episodes of one publication whose titles carry that number.
enum SeriesOrder {
    private struct Mark { let series: String; let number: Int }

    /// A standalone number of up to three digits, or a Roman numeral up to X.
    private static let number = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])(\\d{1,3}|[IVX]{1,4})(?![\\p{L}\\p{N}])")
    private static let episodeKey = try! NSRegularExpression(pattern: "^pub-(.+)_(\\d+)_VIDEO$")
    private static let roman = ["I": 1, "II": 2, "III": 3, "IV": 4, "V": 5, "VI": 6, "VII": 7, "VIII": 8, "IX": 9, "X": 10]

    /// The parts of [video]'s series found in [pool] that come after it, in order.
    static func nextParts(_ video: Video, pool: [Video]) -> [Video] {
        let own = marks(video)
        if own.isEmpty { return [] }
        var seenIds = Set<String>()
        let candidates = pool.filter { $0.id != video.id && seenIds.insert($0.id).inserted }.map { ($0, marks($0)) }
        var best: [Video] = []
        for mark in own {
            var byNumber: [Int: Video] = [:]
            for (other, otherMarks) in candidates {
                if let n = otherMarks.first(where: { $0.series == mark.series })?.number, n > mark.number, byNumber[n] == nil {
                    byNumber[n] = other
                }
            }
            let list = byNumber.keys.sorted().compactMap { byNumber[$0] }
            if list.count > best.count { best = list }
        }
        return best
    }

    static func mayBePart(_ video: Video) -> Bool { !marks(video).isEmpty }

    private static func marks(_ video: Video) -> [Mark] {
        let title = video.title.replacingOccurrences(of: "\u{200B}", with: "")
        let ns = title as NSString
        var result: [Mark] = []
        for m in number.matches(in: title, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: m.range(at: 1))
            guard let n = Int(token) ?? roman[token] else { continue }
            let before = ns.substring(to: m.range.location)
            let after = ns.substring(from: m.range.location + m.range.length)
            result.append(Mark(series: "t:" + before + "#" + after, number: n))
        }
        if let key = video.languageAgnosticNaturalKey {
            let kns = key as NSString
            if let m = episodeKey.firstMatch(in: key, range: NSRange(location: 0, length: kns.length)),
               let n = Int(kns.substring(with: m.range(at: 2))), result.contains(where: { $0.number == n }) {
                result.append(Mark(series: "k:" + kns.substring(with: m.range(at: 1)), number: n))
            }
        }
        return result
    }
}

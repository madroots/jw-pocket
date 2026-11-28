import Foundation

/// "1:02:03" or "4:05".
func formatClock(_ ms: Int64) -> String {
    let total = max(ms / 1000, 0)
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// Duration chip text from seconds; empty when unknown.
func formatDuration(_ seconds: Double?) -> String {
    guard let seconds, seconds > 0 else { return "" }
    return formatClock(Int64(seconds * 1000))
}

/// "12 min left", "1 h 5 min left", in the app language.
func formatTimeLeft(_ remainingMs: Int64) -> String {
    let minutes = Int(remainingMs / 60_000)
    if minutes < 1 { return t("time_left_under_minute") }
    if minutes < 60 { return tp("time_left_minutes", minutes) }
    return t("time_left_hours", minutes / 60, minutes % 60)
}

/// "512 KB", "34.2 MB", "1.5 GB".
func formatBytes(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 MB" }
    if bytes >= 1 << 30 { return String(format: "%.1f GB", Double(bytes) / Double(1 << 30)) }
    if bytes >= 1 << 20 { return String(format: "%.1f MB", Double(bytes) / Double(1 << 20)) }
    return "\((bytes + 1023) / 1024) KB"
}

/// "HD", "4K" or "" from the highest frame height.
func qualityBadge(_ maxHeight: Int) -> String {
    maxHeight >= 2160 ? "4K" : maxHeight >= 720 ? "HD" : ""
}

/// Lower-case, without accents or punctuation: what search and filters compare.
func normalizeText(_ text: String) -> String {
    let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    var out = ""
    var space = false
    for ch in folded {
        if ch.isLetter || ch.isNumber { out.append(ch); space = false }
        else if !space { out.append(" "); space = true }
    }
    return out.trimmingCharacters(in: .whitespaces)
}

// MARK: - WebVTT

/// One subtitle line on screen from [startMs] to [endMs].
struct Cue: Hashable { let startMs: Int64; let endMs: Int64; let text: String }

/// Reads the WebVTT subtitle files jw.org publishes.
enum WebVtt {
    private static let timing = try! NSRegularExpression(pattern: "((?:\\d+:)?\\d{1,2}:\\d{2}[.,]\\d{1,3})\\s*-->\\s*((?:\\d+:)?\\d{1,2}:\\d{2}[.,]\\d{1,3})")
    private static let tag = try! NSRegularExpression(pattern: "<[^>]*>")

    static func parse(_ vtt: String) -> [Cue] {
        var cues: [Cue] = []
        let lines = vtt.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let ns = line as NSString
            guard let m = timing.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { i += 1; continue }
            let start = time(ns.substring(with: m.range(at: 1)))
            let end = time(ns.substring(with: m.range(at: 2)))
            i += 1
            var text: [String] = []
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                text.append(clean(lines[i])); i += 1
            }
            let joined = text.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if let start, let end, !joined.isEmpty { cues.append(Cue(startMs: start, endMs: end, text: joined)) }
        }
        return cues.sorted { $0.startMs < $1.startMs }
    }

    /// The line on screen at [ms], or nil.
    static func cue(at ms: Int64, in cues: [Cue]) -> String? {
        // Binary search for the last cue starting before ms.
        var lo = 0, hi = cues.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].startMs <= ms { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return nil }
        var lines: [String] = []
        var j = found
        while j >= 0, j > found - 3 {
            if cues[j].startMs <= ms, ms < cues[j].endMs { lines.insert(cues[j].text, at: 0) }
            j -= 1
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func time(_ value: String) -> Int64? {
        let parts = value.split(separator: ":").map(String.init)
        guard let seconds = Double(parts.last!.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let minutes = parts.count >= 2 ? Int64(parts[parts.count - 2]) ?? 0 : 0
        let hours = parts.count == 3 ? Int64(parts[0]) ?? 0 : 0
        return (hours * 3600 + minutes * 60) * 1000 + Int64(seconds * 1000)
    }

    private static func clean(_ line: String) -> String {
        let ns = line as NSString
        let stripped = tag.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return stripped.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lrm;", with: "")
            .replacingOccurrences(of: "&rlm;", with: "").replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespaces)
    }
}

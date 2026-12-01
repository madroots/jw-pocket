import Foundation

/*
 * Models of the public JW mediator API (b.jw-cdn.org/apis/mediator/v1), the same
 * fields the Android app reads. Unknown keys are ignored, missing ones get defaults.
 */

struct CategoryResponse: Codable { let category: Category }

struct Category: Codable, Hashable, Identifiable {
    var key: String
    var type: String = ""
    var name: String = ""
    var description: String?
    var images: [String: ImageSet]?
    var subcategories: [Category]?
    var media: [Video]?

    var id: String { key }
    var imageUrl: String? { images.bestUrl(small: true) }
    /// Square artwork (album covers of the music collections), or the best other one.
    var squareImageUrl: String? { images?["sqr"]?.large() ?? imageUrl }

    init(key: String, name: String = "") { self.key = key; self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        images = try? c.decodeIfPresent([String: ImageSet].self, forKey: .images)
        subcategories = try? c.decodeIfPresent([Category].self, forKey: .subcategories)
        media = try? c.decodeIfPresent([Video].self, forKey: .media)
    }
}

struct Video: Codable, Hashable, Identifiable {
    var guid: String?
    var naturalKey: String?
    /// Same for every language version, e.g. "pub-jwb-143_1_VIDEO".
    var languageAgnosticNaturalKey: String?
    var primaryCategory: String?
    var title: String = ""
    var description: String?
    var firstPublished: String?
    var duration: Double?
    var files: [MediaFile]?
    var images: [String: ImageSet]?
    /// Language codes this video is published in (each with its own subtitles).
    var availableLanguages: [String]?

    static let biblePrefix = "bible:"
    static let audioQuality = "MP3"

    init(naturalKey: String? = nil, languageAgnosticNaturalKey: String? = nil, primaryCategory: String? = nil,
         title: String, duration: Double? = nil, files: [MediaFile]? = nil, images: [String: ImageSet]? = nil) {
        self.naturalKey = naturalKey
        self.languageAgnosticNaturalKey = languageAgnosticNaturalKey
        self.primaryCategory = primaryCategory
        self.title = title
        self.duration = duration
        self.files = files
        self.images = images
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guid = try? c.decodeIfPresent(String.self, forKey: .guid)
        naturalKey = try? c.decodeIfPresent(String.self, forKey: .naturalKey)
        languageAgnosticNaturalKey = try? c.decodeIfPresent(String.self, forKey: .languageAgnosticNaturalKey)
        primaryCategory = try? c.decodeIfPresent(String.self, forKey: .primaryCategory)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? ""
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        firstPublished = try? c.decodeIfPresent(String.self, forKey: .firstPublished)
        duration = try? c.decodeIfPresent(Double.self, forKey: .duration)
        files = try? c.decodeIfPresent([MediaFile].self, forKey: .files)
        images = try? c.decodeIfPresent([String: ImageSet].self, forKey: .images)
        availableLanguages = try? c.decodeIfPresent([String].self, forKey: .availableLanguages)
    }

    /// Stable id of this language version: progress, favorites and downloads use it.
    var id: String {
        if let naturalKey { return naturalKey }
        if let guid { return guid }
        if let url = files?.lazy.compactMap(\.progressiveDownloadURL).first {
            return String(stableHash(String(url.split(separator: "?").first ?? "")))
        }
        return String(stableHash(title))
    }

    var durationMs: Int64 { Int64((duration ?? 0) * 1000) }
    var subtitleUrl: String? { files?.lazy.compactMap { $0.subtitles?.url }.first }
    var thumbnailUrl: String? { images.bestUrl(small: true) }
    var posterUrl: String? { images.bestUrl(small: false) }

    private var playable: [MediaFile] { (files ?? []).filter { !($0.progressiveDownloadURL ?? "").isEmpty } }

    /// Quality labels offered, lowest first ("240p", "360p", ...).
    var qualities: [String] {
        var seen = Set<String>()
        return playable.filter { $0.label != nil }.sorted { $0.height < $1.height }
            .compactMap(\.label).filter { seen.insert($0).inserted }
    }

    func file(_ quality: String?) -> MediaFile? {
        let list = playable
        if list.isEmpty { return nil }
        if let quality, let match = list.first(where: { $0.label?.lowercased() == quality.lowercased() }) { return match }
        // Auto: the best quality up to 720p, which suits phones and data plans.
        return list.filter { (1...720).contains($0.height) }.max { $0.height < $1.height } ?? list.min { $0.height < $1.height }
    }

    /// The smallest playable file, for when only the sound is heard.
    func smallestFile() -> MediaFile? {
        playable.filter { $0.height > 0 }.min { $0.height < $1.height } ?? file(nil)
    }

    var maxHeight: Int { files?.map(\.height).max() ?? 0 }
    var publishedDate: String? { firstPublished.map { String($0.prefix(10)) } }

    /// Sound only (songs, audio dramas, the Bible read aloud).
    var isAudio: Bool {
        let list = files ?? []
        return !list.isEmpty && list.allSatisfy { $0.mimetype?.hasPrefix("audio/") == true }
    }

    var isBible: Bool { naturalKey?.hasPrefix(Video.biblePrefix) == true }
    var audioQuality: String? { isAudio ? (files?.first?.label ?? Video.audioQuality) : nil }

    /// jw.org link to this video, for sharing (none for Bible chapters). From `fromMs` on
    /// (whole seconds), jw.org's player starts there instead of at the beginning.
    func shareUrl(_ languageCode: String, fromMs: Int64 = 0) -> String? {
        guard !isBible, let key = languageAgnosticNaturalKey else { return nil }
        let base = "https://www.jw.org/finder?srcid=share&wtlocale=\(languageCode)&lank=\(key)"
        return fromMs >= 1_000 ? base + "&ts=\(fromMs / 1_000)" : base
    }

    static func == (a: Video, b: Video) -> Bool { a.id == b.id && a.title == b.title }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct MediaFile: Codable, Hashable {
    var progressiveDownloadURL: String?
    var label: String?
    var filesize: Int64?
    var subtitles: SubtitleFile?
    var mimetype: String?

    var height: Int { Int((label ?? "").filter(\.isNumber)) ?? 0 }
}

struct SubtitleFile: Codable, Hashable { var url: String? }

struct ImageSet: Codable, Hashable {
    var xs: String?, sm: String?, md: String?, lg: String?, xl: String?
    func small() -> String? { sm ?? md ?? xs ?? lg ?? xl }
    func large() -> String? { lg ?? xl ?? md ?? sm ?? xs }
}

private let imagePreference = ["wss", "lsr", "pnr", "sqr"]

extension Optional where Wrapped == [String: ImageSet] {
    func bestUrl(small: Bool) -> String? {
        guard let map = self else { return nil }
        for key in imagePreference {
            if let set = map[key], let url = small ? set.small() : set.large(), !url.isEmpty { return url }
        }
        for key in map.keys.sorted() {
            if let url = small ? map[key]?.small() : map[key]?.large() { return url }
        }
        return nil
    }
}

struct LanguageResponse: Codable { var languages: [Language] = [] }

struct Language: Codable, Hashable, Identifiable {
    var code: String
    var locale: String?
    var vernacular: String = ""
    var name: String = ""
    /// Sign-language versions have no subtitle files.
    var isSignLanguage: Bool = false
    var id: String { code }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        locale = try? c.decodeIfPresent(String.self, forKey: .locale)
        vernacular = (try? c.decodeIfPresent(String.self, forKey: .vernacular)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        isSignLanguage = (try? c.decodeIfPresent(Bool.self, forKey: .isSignLanguage)) ?? false
    }
}

struct MediaItemsResponse: Codable { var media: [Video] = [] }

/// A titled row of videos: one subcategory of a category.
struct Section: Hashable, Identifiable {
    let key: String
    let title: String
    let videos: [Video]
    var imageUrl: String?
    var id: String { key }
}

/// A browsable category (e.g. "Children") with its rows.
struct CategoryContent: Hashable {
    let category: Category
    let sections: [Section]
}

// MARK: - Publication media (the Bible read aloud)

struct PubMediaResponse: Codable {
    /// language -> format ("MP3", "EPUB") -> files.
    var files: [String: [String: [PubMediaFile]]] = [:]
}

struct PubMediaFile: Codable {
    var title: String?
    var file: PubMediaUrl?
    var filesize: Int64?
    var duration: Double?
    var booknum: Int?
    var track: Int?
    var mimetype: String?
    var markers: PubMediaMarkers?
}

struct PubMediaUrl: Codable { var url: String? }
struct PubMediaMarkers: Codable { var markers: [VerseMarker]? }
struct VerseMarker: Codable { var verseNumber: Int?; var startTime: String? }

/// A string hash that stays the same between runs (Swift's Hasher changes every launch).
func stableHash(_ s: String) -> Int32 {
    var h: Int32 = 0
    for unit in s.utf16 { h = h &* 31 &+ Int32(unit) }
    return h
}

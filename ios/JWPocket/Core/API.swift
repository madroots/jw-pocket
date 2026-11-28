import Foundation

/// Last API responses on disk, one file per key. Never expires by itself: an old copy
/// is still better than nothing when offline.
final class JSONCache: @unchecked Sendable {
    private let dir: URL
    private let fm = FileManager.default

    init(dir: URL) { self.dir = dir }

    private func file(_ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || "_.-".contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent(safe + ".json")
    }

    func read(_ key: String) -> Data? { try? Data(contentsOf: file(key)) }

    func write(_ key: String, _ data: Data) {
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: .atomic)
    }

    /// Age of the saved copy in ms, or nil when there is none.
    func age(_ key: String) -> Int64? {
        guard let attrs = try? fm.attributesOfItem(atPath: file(key).path), let date = attrs[.modificationDate] as? Date else { return nil }
        return Int64(Date().timeIntervalSince(date) * 1000)
    }

    func clear() { try? fm.removeItem(at: dir) }
}

/// Small client for the public mediator API. Every response is also saved in
/// [JSONCache], so screens show the last copy instantly (and offline) while a fresh one loads.
final class MediatorAPI: @unchecked Sendable {
    static let base = "https://b.jw-cdn.org/apis/mediator/v1"
    static let pubMedia = "https://b.jw-cdn.org/apis/pub-media/GETPUBMEDIALINKS"
    private static let bibleAudioKey = "bible_audio_"

    let session: URLSession
    let cache: JSONCache
    private let decoder = JSONDecoder()

    init(cacheDir: URL) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 50 << 20)
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
        cache = JSONCache(dir: cacheDir)
    }

    func category(_ language: String, _ key: String, fresh: Bool) async -> Category? {
        await load("cat_\(language)_\(key)", "\(Self.base)/categories/\(language)/\(key)?detailed=true", fresh, CategoryResponse.self)?.category
    }

    func languages(_ language: String, fresh: Bool) async -> LanguageResponse? {
        await load("langs_\(language)", "\(Self.base)/languages/\(language)/web", fresh, LanguageResponse.self)
    }

    /// The [language] version of the video with [key]; network only.
    func mediaItem(_ language: String, _ key: String) async -> Video? {
        await load(nil, "\(Self.base)/media-items/\(language)/\(key)", true, MediaItemsResponse.self)?.media.first
    }

    /// The Bible read aloud in [language]: every chapter with its verse timings (cached).
    func bibleAudio(_ language: String, fresh: Bool) async -> PubMediaResponse? {
        await load(Self.bibleAudioKey + language, "\(Self.pubMedia)?output=json&alllangs=0&pub=nwt&fileformat=MP3&langwritten=\(language)", fresh, PubMediaResponse.self)
    }

    func bibleAudioAge(_ language: String) -> Int64? { cache.age(Self.bibleAudioKey + language) }

    /// The Bible's EPUB in [language] (its text, to follow along); network only.
    func bibleEpub(_ language: String) async -> PubMediaFile? {
        await load(nil, "\(Self.pubMedia)?output=json&alllangs=0&pub=nwt&fileformat=EPUB&langwritten=\(language)", true, PubMediaResponse.self)?
            .files[language]?["EPUB"]?.first
    }

    private func load<T: Decodable>(_ cacheKey: String?, _ url: String, _ fresh: Bool, _ type: T.Type) async -> T? {
        if !fresh {
            guard let cacheKey, let data = cache.read(cacheKey) else { return nil }
            return try? decoder.decode(T.self, from: data)
        }
        guard let data = await getData(url), let decoded = try? decoder.decode(T.self, from: data) else { return nil }
        if let cacheKey { cache.write(cacheKey, data) }
        return decoded
    }

    /// GET [url]; nil on any network or HTTP error.
    func getData(_ url: String) async -> Data? {
        guard let u = URL(string: url) else { return nil }
        do {
            let (data, response) = try await session.data(from: u)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            return data
        } catch { return nil }
    }

    func getText(_ url: String) async -> String? {
        guard let data = await getData(url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Downloads [url] into [target] (written atomically); false on failure.
    func download(_ url: String, to target: URL) async -> Bool {
        guard let u = URL(string: url) else { return false }
        do {
            let (tmp, response) = try await session.download(from: u)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: tmp, to: target)
            return true
        } catch { return false }
    }
}

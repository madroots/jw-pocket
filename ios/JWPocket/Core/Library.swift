import Foundation

/// What a screen shows while content loads: the last copy first, then fresh data.
enum Load<T> {
    case loading
    /// [refreshing]: a fresh copy is still on its way. [offline]: the fresh copy failed.
    case ready(T, refreshing: Bool = false, offline: Bool = false)
    case failed(String)

    var data: T? { if case .ready(let d, _, _) = self { return d }; return nil }
    var isLoading: Bool { if case .loading = self { return true }; return false }
    var refreshing: Bool { if case .ready(_, let r, _) = self { return r }; return false }
    var offline: Bool { if case .ready(_, _, let o) = self { return o }; return false }
    var failure: String? { if case .failed(let m) = self { return m }; return nil }
}

/// A search hit: the video and the row it was found in.
struct SearchHit: Hashable { let video: Video; let section: String; let category: String }

/// The video library. Each top category comes back with all its rows in one request;
/// the whole library (for search) is about fifteen.
actor LibraryRepository {
    static let root = "VideoOnDemand"
    static let latest = "LatestVideos"
    static let audio = "Audio"
    static let audioDramas = "Dramas"
    static let audioBibleReadings = "DramaticBibleReadings"
    static let audioCategories = [audio, audioDramas, audioBibleReadings]
    /// Audio-described copies of videos found elsewhere; left out of search to avoid doubles.
    private static let notSearched: Set<String> = ["VODAudioDescriptions"]

    private let api: MediatorAPI
    private var memory: [String: CategoryContent] = [:]

    init(api: MediatorAPI) { self.api = api }

    nonisolated func rootCategories(_ language: String) -> AsyncStream<Load<[Category]>> {
        cachedThenFresh(language, Self.root) { $0.subcategories ?? [] }
    }

    nonisolated func latest(_ language: String) -> AsyncStream<Load<[Video]>> {
        cachedThenFresh(language, Self.latest) { $0.media ?? [] }
    }

    /// One category with its rows: memory or saved copy first, then fresh.
    nonisolated func category(_ language: String, _ key: String) -> AsyncStream<Load<CategoryContent>> {
        AsyncStream { continuation in
            let task = Task {
                let memKey = "\(language)|\(key)"
                if let mem = await self.memoryGet(memKey) {
                    continuation.yield(.ready(mem, refreshing: true))
                } else if let cached = await self.api.category(language, key, fresh: false) {
                    continuation.yield(.ready(await self.toContent(language, cached, fresh: false), refreshing: true))
                } else {
                    continuation.yield(.loading)
                }
                if let fresh = await self.api.category(language, key, fresh: true) {
                    let content = await self.toContent(language, fresh, fresh: true)
                    await self.memorySet(memKey, content)
                    continuation.yield(.ready(content))
                } else if let mem = await self.memoryGet(memKey) {
                    continuation.yield(.ready(mem, offline: true))
                } else if let cached = await self.api.category(language, key, fresh: false) {
                    continuation.yield(.ready(await self.toContent(language, cached, fresh: false), offline: true))
                } else {
                    continuation.yield(.failed(t("load_category_failed")))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Searches every title and description of the library; accents and case don't matter.
    func search(_ language: String, _ query: String) async -> [SearchHit] {
        let terms = normalizeText(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        if terms.isEmpty { return [] }
        let all = await index(language)
        var seen = Set<String>()
        var titleHits: [SearchHit] = [], otherHits: [SearchHit] = []
        for hit in all where seen.insert(hit.video.id).inserted {
            let title = normalizeText(hit.video.title)
            if terms.allSatisfy({ title.contains($0) }) { titleHits.append(hit) }
            else {
                let desc = normalizeText(hit.video.description ?? "")
                if terms.allSatisfy({ title.contains($0) || desc.contains($0) }) { otherHits.append(hit) }
            }
        }
        let first = terms[0]
        let sorted = titleHits.enumerated().sorted { a, b in
            let pa = normalizeText(a.element.video.title).hasPrefix(first) ? 0 : 1
            let pb = normalizeText(b.element.video.title).hasPrefix(first) ? 0 : 1
            return pa != pb ? pa < pb : a.offset < b.offset
        }.map(\.element)
        return Array((sorted + otherHits).prefix(200))
    }

    /// Every video of the library, loading what isn't loaded yet (four at a time).
    func index(_ language: String) async -> [SearchHit] {
        var roots = await api.category(language, Self.root, fresh: false)
        if roots == nil { roots = await api.category(language, Self.root, fresh: true) }
        let keys = (roots?.subcategories ?? []).map(\.key).filter { !Self.notSearched.contains($0) } + Self.audioCategories
        var contents: [CategoryContent] = []
        for chunk in stride(from: 0, to: keys.count, by: 4).map({ Array(keys[$0..<min($0 + 4, keys.count)]) }) {
            await withTaskGroup(of: CategoryContent?.self) { group in
                for key in chunk {
                    group.addTask {
                        if let mem = await self.memoryGet("\(language)|\(key)") { return mem }
                        var cat = await self.api.category(language, key, fresh: false)
                        if cat == nil { cat = await self.api.category(language, key, fresh: true) }
                        guard let cat else { return nil }
                        let content = await self.toContent(language, cat, fresh: false)
                        await self.memorySet("\(language)|\(key)", content)
                        return content
                    }
                }
                for await c in group { if let c { contents.append(c) } }
            }
        }
        // Keep the library's order of categories.
        let order = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        contents.sort { (order[$0.category.key] ?? 0) < (order[$1.category.key] ?? 0) }
        return contents.flatMap { content in
            content.sections.flatMap { section in section.videos.map { SearchHit(video: $0, section: section.title, category: content.category.name) } }
        }
    }

    /// Videos of one row (e.g. a video's primaryCategory), saved copy first.
    func row(_ language: String, _ key: String) async -> [Video]? {
        if let c = await api.category(language, key, fresh: false) { return c.media }
        return await api.category(language, key, fresh: true)?.media
    }

    /// The freshest copy of a video loaded in this session.
    func findLoaded(_ videoId: String) -> Video? {
        for content in memory.values {
            for section in content.sections {
                if let v = section.videos.first(where: { $0.id == videoId }) { return v }
            }
        }
        return nil
    }

    func clearMemory() { memory.removeAll() }

    private func memoryGet(_ key: String) -> CategoryContent? { memory[key] }
    private func memorySet(_ key: String, _ value: CategoryContent) { memory[key] = value }

    private nonisolated func cachedThenFresh<T>(_ language: String, _ key: String, _ map: @escaping (Category) -> T) -> AsyncStream<Load<T>> {
        AsyncStream { continuation in
            let task = Task {
                let cached = await self.api.category(language, key, fresh: false)
                if let cached { continuation.yield(.ready(map(cached), refreshing: true)) } else { continuation.yield(.loading) }
                if let fresh = await self.api.category(language, key, fresh: true) {
                    continuation.yield(.ready(map(fresh)))
                } else if let cached {
                    continuation.yield(.ready(map(cached), offline: true))
                } else {
                    continuation.yield(.failed(t("load_offline_empty")))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Rows of a category. A row that arrives empty (a deeper container) is loaded on its own.
    private func toContent(_ language: String, _ category: Category, fresh: Bool) async -> CategoryContent {
        let subs = category.subcategories ?? []
        if subs.isEmpty {
            let media = category.media ?? []
            return CategoryContent(category: category, sections: media.isEmpty ? [] : [Section(key: category.key, title: category.name, videos: media)])
        }
        var results = [Int: [Section]]()
        await withTaskGroup(of: (Int, [Section]).self) { group in
            for (i, sub) in subs.enumerated() {
                group.addTask {
                    if let media = sub.media, !media.isEmpty {
                        return (i, [Section(key: sub.key, title: sub.name, videos: media, imageUrl: sub.squareImageUrl)])
                    }
                    var loaded = await self.api.category(language, sub.key, fresh: fresh)
                    if loaded == nil { loaded = await self.api.category(language, sub.key, fresh: !fresh) }
                    guard let loaded else { return (i, []) }
                    if let media = loaded.media, !media.isEmpty {
                        return (i, [Section(key: sub.key, title: sub.name, videos: media, imageUrl: sub.squareImageUrl)])
                    }
                    return (i, (loaded.subcategories ?? []).compactMap { s in
                        guard let m = s.media, !m.isEmpty else { return nil }
                        return Section(key: s.key, title: s.name, videos: m, imageUrl: s.squareImageUrl)
                    })
                }
            }
            for await (i, sections) in group { results[i] = sections }
        }
        return CategoryContent(category: category, sections: (0..<subs.count).flatMap { results[$0] ?? [] })
    }
}

import SwiftUI

/// Loads one category (saved copy first, then fresh) for the views that show it.
@MainActor
@Observable
final class CategoryLoader {
    var content: Load<CategoryContent> = .loading
    func load(_ app: AppModel, _ key: String) async {
        for await s in app.library.category(app.settings.current.languageCode, key) { content = s }
    }
}

/// All categories as a picture grid, or (switched to Audio) the music, dramas and readings.
struct BrowseView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var mode = 0
    @State var categories: Load<[Category]> = .loading

    var body: some View {
        VStack(spacing: 0) {
            Segmented(options: [t("browse_videos"), t("browse_audio")], selected: $mode)
                .padding(.horizontal, 16).padding(.vertical, 8)
            if mode == 1 { AudioBrowse() } else { videoGrid }
        }
        .navigationTitle(t("nav_browse"))
        .pocketPage()
        .task(id: app.settings.current.languageCode) {
            for await s in app.library.rootCategories(app.settings.current.languageCode) { categories = s }
        }
    }

    private var videoGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                switch categories {
                case .ready(let list, _, _):
                    ForEach(list) { cat in CategoryTile(category: cat) { app.ui.paths[.browse, default: []].append(.category(cat.key)) } }
                case .failed(let message):
                    EmptyState(icon: "icloud.slash", title: t("browse_error_library"), message: message).gridCellColumns(2)
                case .loading:
                    ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 12).fill(c.surfaceHigh).aspectRatio(16 / 10, contentMode: .fit) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16)
        }
        .refreshable { await reload() }
    }

    private func reload() async {
        for await s in app.library.rootCategories(app.settings.current.languageCode) { categories = s }
    }
}

/// One category: a row per section; "See all" opens the section as a grid.
struct CategoryView: View {
    let key: String
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var loader = CategoryLoader()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if loader.content.offline {
                    Text(t("common_offline_cached")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(16)
                }
                switch loader.content {
                case .ready(let content, _, _):
                    ForEach(content.sections) { section in
                        VideoRow(title: section.title, videos: section.videos,
                                 onSeeAll: section.videos.count > 4 ? { app.ui.paths[app.ui.tab, default: []].append(.section(key, section.key)) } : nil)
                    }
                case .failed(let message):
                    EmptyState(icon: "icloud.slash", title: t("browse_error_category"), message: message)
                case .loading:
                    ForEach(0..<4, id: \.self) { _ in PlaceholderRow() }
                }
                Spacer().frame(height: 16)
            }
        }
        .refreshable { await loader.load(app, key) }
        .navigationTitle(loader.content.data?.category.name ?? "")
        .task(id: app.settings.current.languageCode) { await loader.load(app, key) }
    }
}

/// Every video of one section, as a grid.
struct SectionView: View {
    let categoryKey: String
    let sectionKey: String
    @Environment(AppModel.self) private var app
    @State var loader = CategoryLoader()

    var body: some View {
        let section = loader.content.data?.sections.first { $0.key == sectionKey }
        let videos = section?.videos ?? []
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading, spacing: 16) {
                ForEach(videos) { VideoCard(video: $0, row: videos, width: nil) }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .navigationTitle(section?.title ?? "")
        .task(id: app.settings.current.languageCode) { await loader.load(app, categoryKey) }
    }
}

/// Browse › Audio: the music collections as albums, then audio dramas and dramatic Bible readings.
struct AudioBrowse: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var music = CategoryLoader()
    @State var dramas = CategoryLoader()
    @State var readings = CategoryLoader()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: t("audio_music"))
                switch music.content {
                case .ready(let content, _, _):
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(content.sections) { section in
                                AlbumTile(section: section) { app.ui.paths[.browse, default: []].append(.album(section.key)) }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                case .failed(let message): EmptyState(icon: "icloud.slash", title: t("browse_error_category"), message: message)
                case .loading: PlaceholderRow()
                }
                ForEach([dramas, readings], id: \.self) { loader in
                    switch loader.content {
                    case .ready(let content, _, _):
                        ForEach(content.sections) { section in
                            SectionHeader(title: content.category.name)
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 12) {
                                    ForEach(section.videos) { AudioCard(video: $0, row: section.videos) }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    case .failed: EmptyView()
                    case .loading: PlaceholderRow()
                    }
                }
                Spacer().frame(height: 16)
            }
        }
        .task(id: app.settings.current.languageCode) {
            async let a: Void = music.load(app, LibraryRepository.audio)
            async let b: Void = dramas.load(app, LibraryRepository.audioDramas)
            async let d: Void = readings.load(app, LibraryRepository.audioBibleReadings)
            _ = await (a, b, d)
        }
    }
}

extension CategoryLoader: Hashable {
    nonisolated static func == (a: CategoryLoader, b: CategoryLoader) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}

private struct Cover: View {
    let url: String?
    let size: CGFloat
    @Environment(\.pocket) private var c
    var body: some View {
        ZStack {
            c.surfaceHigh
            Image(systemName: "music.note").foregroundStyle(c.textMuted)
            if url != nil { RemoteImage(url: url, maxPoints: size) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct AlbumTile: View {
    let section: Section
    let action: () -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Cover(url: section.imageUrl ?? section.videos.first?.thumbnailUrl, size: 124)
                Text(section.title).font(.pBodySmall).foregroundStyle(c.textPrimary).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 6)
                Text(tp("album_songs", section.videos.count)).font(.pLabelSmall).foregroundStyle(c.textMuted)
            }
            .frame(width: 124, alignment: .leading)
        }
        .buttonStyle(PressStyle())
    }
}

/// A drama or reading: tap to play it, the rest of its row follows.
private struct AudioCard: View {
    let video: Video
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        Button { app.play(video, row: row) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Cover(url: video.posterUrl, size: 140)
                Text(video.title).font(.pBodySmall).foregroundStyle(c.textPrimary).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 6)
                Text(formatDuration(video.duration)).font(.pLabelSmall).foregroundStyle(c.textMuted)
            }
            .frame(width: 140, alignment: .leading)
        }
        .buttonStyle(PressStyle())
        .videoMenu(video, row: row)
    }
}

/// A songbook: Play all, Shuffle, Download all, and the songs, found by number or title.
struct AlbumView: View {
    let sectionKey: String
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var loader = CategoryLoader()
    @State var query = ""
    @State var confirmDownload = false

    var body: some View {
        let section = loader.content.data?.sections.first { $0.key == sectionKey }
        let tracks = section?.videos ?? []
        let q = normalizeText(query)
        let shown = q.isEmpty ? tracks : tracks.filter { track in
            let (number, title) = splitNumber(track.title)
            return number == q || normalizeText(title).contains(q)
        }
        let allDownloaded = !tracks.isEmpty && tracks.allSatisfy { app.downloads.items[$0.id] != nil }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let section {
                    HStack(spacing: 14) {
                        Cover(url: section.imageUrl, size: 112)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title).font(.pTitleLarge).foregroundStyle(c.textPrimary)
                            Text(tp("album_songs", tracks.count) + " · " + formatDuration(tracks.reduce(0) { $0 + ($1.duration ?? 0) }))
                                .font(.pBodySmall).foregroundStyle(c.textSecondary)
                        }
                    }
                    .padding(16)
                    HStack(spacing: 8) {
                        AlbumButton(icon: "play.fill", label: t("album_play_all"), primary: true) {
                            if let first = tracks.first { app.play(first, row: tracks, fromStart: true) }
                        }
                        AlbumButton(icon: "shuffle", label: t("album_shuffle")) {
                            let shuffled = tracks.shuffled()
                            if let first = shuffled.first { app.play(first, row: shuffled, fromStart: true) }
                        }
                        AlbumButton(icon: allDownloaded ? "checkmark.circle.fill" : "arrow.down.to.line", label: nil, enabled: !allDownloaded) { confirmDownload = true }
                    }
                    .padding(.horizontal, 16)
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(c.textSecondary)
                        TextField(t("album_search"), text: $query).foregroundStyle(c.textPrimary)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Capsule().stroke(c.surfaceHighest, lineWidth: 1))
                    .padding(.horizontal, 16).padding(.vertical, 12)

                    ForEach(shown) { track in
                        let parts = splitNumber(track.title)
                        let number = parts.0, title = parts.1
                        let current = app.player.video?.id == track.id
                        Button { app.play(track, row: tracks) } label: {
                            HStack(spacing: 0) {
                                Group {
                                    if current { Image(systemName: "waveform").foregroundStyle(c.accent).symbolEffect(.variableColor.iterative, isActive: app.player.isPlaying) }
                                    else { Text(number).font(.pBody).foregroundStyle(c.textMuted) }
                                }
                                .frame(width: 36, alignment: .leading)
                                Text(title).font(.pBodyLarge).foregroundStyle(current ? c.accent : c.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer(minLength: 6)
                                if app.downloads.items[track.id]?.isDone == true {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(c.success).padding(.horizontal, 6)
                                }
                                Text(formatDuration(track.duration)).font(.pBodySmall).foregroundStyle(c.textMuted).monospacedDigit()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(current ? c.surface : .clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .videoMenu(track, row: tracks)
                    }
                }
            }
            .padding(.bottom, 16)
        }
        .navigationTitle(section?.title ?? "")
        .task(id: app.settings.current.languageCode) { await loader.load(app, LibraryRepository.audio) }
        .alert(t("album_download_title", tracks.filter { app.downloads.items[$0.id] == nil }.count), isPresented: $confirmDownload) {
            Button(t("common_download")) {
                let language = app.settings.current.languageCode
                for track in tracks where app.downloads.items[track.id] == nil {
                    if let q = track.audioQuality { app.downloads.download(track, quality: q, language: language) }
                }
            }
            Button(t("common_cancel"), role: .cancel) {}
        } message: {
            Text(t("album_download_body", formatBytes(tracks.filter { app.downloads.items[$0.id] == nil }.reduce(0) { $0 + ($1.files?.first?.filesize ?? 0) })))
        }
    }
}

private struct AlbumButton: View {
    let icon: String
    let label: String?
    var primary = false
    var enabled = true
    let action: () -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(primary ? c.onAccent : (!enabled ? c.success : c.textPrimary))
                if let label { Text(label).font(.pLabelLarge).foregroundStyle(primary ? c.onAccent : c.textPrimary) }
            }
            .frame(maxWidth: label == nil ? nil : .infinity)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(primary ? c.accent : c.surfaceHigh, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
    }
}

/// "151. Title" -> ("151", "Title"); titles without a number keep it empty.
func splitNumber(_ title: String) -> (String, String) {
    guard let dot = title.firstIndex(of: "."), title[..<dot].allSatisfy(\.isNumber), dot != title.startIndex else { return ("", title) }
    return (String(title[..<dot]), title[title.index(after: dot)...].trimmingCharacters(in: .whitespaces))
}

import SwiftUI

/// What a download is, for the "On this phone" lines of the Library; each has its own list.
enum DownloadKind: String, CaseIterable, Hashable {
    case videos = "Videos", music = "Music", bible = "Bible", dramas = "Dramas"

    var label: String {
        switch self {
        case .videos: return t("library_kind_videos")
        case .music: return t("audio_music")
        case .bible: return t("nav_bible")
        case .dramas: return t("library_kind_dramas")
        }
    }

    var icon: String {
        switch self {
        case .videos: return "film"
        case .music: return "music.note"
        case .bible: return "book"
        case .dramas: return "headphones"
        }
    }

    static func of(_ video: Video) -> DownloadKind {
        if video.isBible { return .bible }
        if !video.isAudio { return .videos }
        if video.primaryCategory == LibraryRepository.audioDramas || video.primaryCategory == LibraryRepository.audioBibleReadings { return .dramas }
        return .music
    }
}

/// Library overview: storage, pending downloads, favorites, what's on this phone, clips and recently played.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var confirmDeleteAll = false
    private let rowLimit = 20

    var body: some View {
        let items = app.downloads.sorted
        let pending = items.filter { !$0.isDone }
        let kinds = Dictionary(grouping: items) { DownloadKind.of($0.video) }
        let favorites = app.favorites.favorites
        let clips = app.clips.clips
        let history = app.progress.history
        let total = items.reduce(Int64(0)) { $0 + $1.bytes }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header(canDelete: !items.isEmpty)
                if !items.isEmpty {
                    Text(t("library_storage", formatBytes(total), formatBytes(app.downloads.storage().freeBytes)))
                        .font(.pBody).foregroundStyle(c.textSecondary).padding(.horizontal, 20).padding(.bottom, 8)
                }
                if !pending.isEmpty { PendingCard(pending: pending) }
                if !favorites.isEmpty {
                    VideoRow(title: t("library_favorites"), videos: Array(favorites.prefix(rowLimit)), onSeeAll: { push(.favorites) }, icon: "heart")
                }
                if !kinds.isEmpty {
                    SectionHeader(title: t("library_on_phone"))
                    ForEach(DownloadKind.allCases, id: \.self) { kind in
                        if let list = kinds[kind] { KindLine(kind: kind, items: list) { push(.downloads(kind)) } }
                    }
                }
                if !clips.isEmpty {
                    SectionHeader(title: t("library_clips"), onSeeAll: { push(.clips) }, icon: "scissors")
                    ClipsRow(clips: Array(clips.prefix(rowLimit)))
                }
                if !history.isEmpty {
                    VideoRow(title: t("library_recent"), videos: history.prefix(rowLimit).map(\.video), onSeeAll: { push(.history) },
                             icon: "clock.arrow.circlepath", seeAllText: t("library_history"))
                }
                if items.isEmpty && favorites.isEmpty && clips.isEmpty && history.isEmpty {
                    EmptyState(icon: "heart", title: t("library_empty_title"), message: t("library_empty_body")) {
                        Button(t("library_find_videos")) { app.ui.open(.browse) }.foregroundStyle(c.accent)
                    }
                }
                Spacer().frame(height: 16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(c.background.ignoresSafeArea())
        .alert(t("library_delete_all_title"), isPresented: $confirmDeleteAll) {
            Button(t("library_delete_all"), role: .destructive) { app.downloads.removeAll() }
            Button(t("common_cancel"), role: .cancel) {}
        } message: { Text(t("library_delete_all_message", formatBytes(total))) }
    }

    private func push(_ route: Route) { app.ui.paths[.library, default: []].append(route) }

    /// "Library" and its ⋯ menu: Wi-Fi only downloads, delete every download.
    private func header(canDelete: Bool) -> some View {
        HStack {
            Text(t("nav_library")).font(.pHeadline).foregroundStyle(c.textPrimary)
            Spacer()
            Menu {
                Toggle(t("library_wifi_only"), isOn: Binding(get: { app.settings.current.wifiOnlyDownloads },
                                                             set: { v in app.settings.update { $0.wifiOnlyDownloads = v } }))
                Button(role: .destructive) { confirmDeleteAll = true } label: { Label(t("library_menu_delete_all"), systemImage: "trash") }
                    .disabled(!canDelete)
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 22)).foregroundStyle(c.textPrimary).frame(width: 44, height: 44)
            }
            .accessibilityLabel(t("common_more"))
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.top, 8).padding(.bottom, 4)
    }
}

/// One "On this phone" line: what kind, how many and how big.
private struct KindLine: View {
    let kind: DownloadKind
    let items: [DownloadItem]
    let action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        let size = formatBytes(items.reduce(0) { $0 + $1.bytes })
        let summary: String = {
            switch kind {
            case .videos: return tp("library_downloads_summary", items.count, size)
            case .music: return tp("album_songs", items.count) + " · " + size
            case .bible: return tp("bible_chapters", items.count) + " · " + size
            case .dramas: return tp("library_recordings", items.count) + " · " + size
            }
        }()
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: kind.icon).font(.system(size: 18)).foregroundStyle(c.textSecondary)
                    .frame(width: 40, height: 40).background(c.surfaceHigh, in: Circle())
                // Long names (French "Représentations théâtrales") take a second line rather than an ellipsis.
                Text(kind.label).font(.pBodyLarge).foregroundStyle(c.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(summary).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1).fixedSize()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(c.textSecondary)
            }
            .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Downloads still on their way, compactly; all of them are in their own lists too.
private struct PendingCard: View {
    let pending: [DownloadItem]
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t("library_in_progress")).font(.pLabelLarge).foregroundStyle(c.textSecondary).padding(.horizontal, 16).padding(.vertical, 4)
            ForEach(pending.prefix(3)) { item in
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.video.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(1)
                            Text(downloadStatusText(item)).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1)
                        }
                        Spacer()
                        DownloadMenu(item: item, row: [])
                    }
                    if item.status != .failed {
                        ProgressView(value: item.progress).tint(c.accent).padding(.trailing, 12).padding(.bottom, 6)
                    }
                }
                .padding(.leading, 16)
            }
            if pending.count > 3 {
                Text(tp("library_pending_more", pending.count - 3)).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
        .padding(.vertical, 8)
        .background(c.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

/// Where a download stands, in one line.
func downloadStatusText(_ item: DownloadItem) -> String {
    switch item.status {
    case .done: return "\(formatDuration(item.video.duration)) · \(item.quality) · \(formatBytes(item.bytes))"
    case .downloading: return t("library_status_downloading", Int(item.progress * 100), formatBytes(item.totalBytes))
    case .queued: return t("library_status_queued")
    case .waiting: return t("common_waiting_for_wifi")
    case .paused: return t("library_status_paused", Int(item.progress * 100))
    case .failed: return t("library_status_failed").replacingOccurrences(of: "⋮", with: "⋯")
    }
}

/// ⋯ (or the progress badge while pending) with play, pause, resume, retry and delete.
struct DownloadMenu: View {
    let item: DownloadItem
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        Menu {
            if item.isDone { Button { app.play(item.video, row: row) } label: { Label(t("common_play"), systemImage: "play.fill") } }
            if item.isActive { Button { app.downloads.pause(item.id) } label: { Label(t("common_pause"), systemImage: "pause.fill") } }
            if item.status == .paused { Button { app.downloads.resume(item.id) } label: { Label(t("common_resume"), systemImage: "play.fill") } }
            if item.status == .failed { Button { app.downloads.retry(item.id) } label: { Label(t("common_retry"), systemImage: "arrow.clockwise") } }
            Button(role: .destructive) { app.downloads.remove(item.id) } label: {
                Label(t(item.isDone ? "common_delete_download" : "common_cancel_download"), systemImage: "trash")
            }
        } label: {
            Group {
                if item.isDone { Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(c.textSecondary) }
                else { DownloadBadge(item: item, size: 30) }
            }
            .frame(width: 44, height: 44)
        }
        .accessibilityLabel(t("common_more"))
    }
}

/// Library › On this phone › one kind: pending first. Bible chapters are listed by language and book.
struct LibraryDownloadsView: View {
    let kind: DownloadKind
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var deleting: (String, [DownloadItem])? = nil

    var body: some View {
        Group {
            if kind == .bible { bible } else { list }
        }
        .navigationTitle(kind.label)
    }

    private var list: some View {
        let items = app.downloads.sorted.filter { DownloadKind.of($0.video) == kind }
        let done = items.filter(\.isDone)
        let pending = items.filter { !$0.isDone }
        let row = done.map(\.video)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    EmptyState(icon: "arrow.down.circle", title: t("library_downloads_empty_title"), message: t("library_downloads_empty_body")) {
                        Button(t("library_find_videos")) { app.ui.open(.browse) }.foregroundStyle(c.accent)
                    }
                }
                if !pending.isEmpty {
                    header(t("library_in_progress"))
                    ForEach(pending) { DownloadRow(item: $0, row: row) }
                }
                if !done.isEmpty {
                    header(t("common_ready_offline"))
                    ForEach(done) { DownloadRow(item: $0, row: row) }
                }
            }
            .padding(.bottom, 16)
        }
    }

    private var bible: some View {
        let settings = app.settings.current
        let chapters = app.downloads.items.values.compactMap { item -> ((Int, Int), DownloadItem)? in
            BibleRepository.bookAndChapter(item.id).map { ($0, item) }
        }.sorted { $0.0.0 != $1.0.0 ? $0.0.0 < $1.0.0 : $0.0.1 < $1.0.1 }
        let byLanguage = Dictionary(grouping: chapters) { BibleRepository.language(of: $0.1.video) }
        let languages = byLanguage.keys.sorted { a, b in
            let fa = a != settings.bibleLanguageCode, fb = b != settings.bibleLanguageCode
            return fa != fb ? !fa : app.languages.name(a) < app.languages.name(b)
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if chapters.isEmpty {
                    EmptyState(icon: "book", title: t("library_bible_empty_title"), message: t("library_bible_empty_body")) {
                        Button(t("library_bible_open")) { app.ui.open(.bible) }.foregroundStyle(c.accent)
                    }
                }
                ForEach(languages, id: \.self) { language in
                    let inLanguage = byLanguage[language] ?? []
                    let row = inLanguage.filter { $0.1.isDone }.map(\.1.video)
                    let numbers = Array(Set(inLanguage.map(\.0.0))).sorted()
                    let names = app.bible.loadedBooks(language)
                    if languages.count > 1 || language != settings.bibleLanguageCode {
                        Text(app.languages.name(language)).font(.pTitleLarge).foregroundStyle(c.textPrimary).padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 4)
                    }
                    ForEach(numbers, id: \.self) { number in
                        let items = inLanguage.filter { $0.0.0 == number }.map(\.1)
                        let name = names?.first { $0.number == number }?.name ?? String(items[0].video.title.split(separator: " ").dropLast().joined(separator: " "))
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.pTitleMedium).foregroundStyle(c.textPrimary)
                                Text(tp("bible_chapters", items.count) + " · " + formatBytes(items.reduce(0) { $0 + $1.bytes })).font(.pBodySmall).foregroundStyle(c.textSecondary)
                            }
                            Spacer()
                            Button { deleting = (name, items) } label: { Image(systemName: "trash").foregroundStyle(c.textSecondary).frame(width: 44, height: 44) }
                                .accessibilityLabel(t("common_delete_download"))
                        }
                        .padding(.leading, 16).padding(.top, 12)
                        ForEach(items) { DownloadRow(item: $0, row: row) }
                    }
                }
            }
            .padding(.bottom, 16)
        }
        .alert(t("library_bible_delete_title", deleting?.0 ?? ""), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(t("common_delete_download"), role: .destructive) { deleting?.1.forEach { app.downloads.remove($0.id) }; deleting = nil }
            Button(t("common_cancel"), role: .cancel) { deleting = nil }
        } message: {
            Text(t("library_bible_delete_body", deleting?.1.count ?? 0, formatBytes(deleting?.1.reduce(0) { $0 + $1.bytes } ?? 0)))
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.pTitleMedium).foregroundStyle(c.textPrimary).padding(.leading, 16).padding(.top, 12).padding(.bottom, 4)
    }
}

/// A download in a list; [row] is what plays after it.
private struct DownloadRow: View {
    let item: DownloadItem
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(spacing: 0) {
            VideoListItem(video: item.video, row: row, detail: downloadStatusText(item),
                          onTap: item.isDone ? { app.play(item.video, row: row) } : nil) {
                DownloadMenu(item: item, row: row)
            }
            if !item.isDone && item.status != .failed {
                ProgressView(value: item.progress).tint(c.accent).padding(.horizontal, 16)
            }
        }
    }
}

/// Library › Favorites.
struct LibraryFavoritesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        let favorites = app.favorites.favorites
        ScrollView {
            LazyVStack(spacing: 0) {
                if favorites.isEmpty {
                    EmptyState(icon: "heart", title: t("library_favorites_empty_title"), message: t("library_favorites_empty_body")) {
                        Button(t("library_find_videos")) { app.ui.open(.browse) }.foregroundStyle(c.accent)
                    }
                }
                ForEach(favorites) { VideoListItem(video: $0, row: favorites) }
            }
        }
        .navigationTitle(t("library_favorites"))
    }
}

/// Library › Recently played › History, which can be cleared.
struct LibraryHistoryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var confirm = false
    var body: some View {
        let history = app.progress.history
        let row = history.map(\.video)
        ScrollView {
            LazyVStack(spacing: 0) {
                if history.isEmpty {
                    EmptyState(icon: "clock.arrow.circlepath", title: t("library_history_empty_title"), message: t("library_history_empty_body")) {
                        Button(t("library_find_videos")) { app.ui.open(.browse) }.foregroundStyle(c.accent)
                    }
                }
                ForEach(history, id: \.video.id) { w in
                    VideoListItem(video: w.video, row: row, detail: w.finished ? t("common_watched") : formatTimeLeft(w.remainingMs))
                }
            }
        }
        .navigationTitle(t("library_history"))
        .toolbar {
            if !history.isEmpty { Button(t("library_clear_history")) { confirm = true }.foregroundStyle(c.textSecondary) }
        }
        .alert(t("library_clear_history_title"), isPresented: $confirm) {
            Button(t("library_clear_history_confirm"), role: .destructive) { app.progress.clearHistory() }
            Button(t("common_cancel"), role: .cancel) {}
        } message: { Text(t("library_clear_history_message")) }
    }
}

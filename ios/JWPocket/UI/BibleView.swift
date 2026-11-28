import SwiftUI

/// The Bible tab: carry on where you stopped, how far you've come, and the books of the
/// Hebrew-Aramaic and Greek Scriptures with their progress.
struct BibleView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var failed = false
    @State var greek: Int? = nil

    var body: some View {
        let language = app.settings.current.bibleLanguageCode
        let books = app.bible.loadedBooks(language)
        let states = app.progress.states
        let all = (books ?? []).flatMap(\.chapters)
        let next = BibleProgress.next(states, all)
        let heardTotal = BibleProgress.heard(states, all)
        let weekAgo = nowMs() - 7 * 24 * 60 * 60_000
        let heardWeek = BibleProgress.heardSince(states, all, weekAgo)
        let showGreek = (greek ?? ((next?.0.book ?? 1) > 39 ? 1 : 0)) == 1
        let selection = Binding(get: { showGreek ? 1 : 0 }, set: { greek = $0 })

        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("nav_bible")).font(.pHeadline).foregroundStyle(c.textPrimary)
                    Text(t("bible_translation")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                }
                .padding(.top, 16)
                if let books {
                    if let next { BibleContinueCard(chapter: next.0, position: next.1, all: all) }
                    HStack(spacing: 8) {
                        Stat(value: "\(heardTotal)", of: "/ \(all.count)", label: t("bible_heard"))
                        Stat(value: "\(heardWeek)", of: nil, label: t("bible_this_week"))
                    }
                    Segmented(options: [t("bible_hebrew"), t("bible_greek")], selected: selection).padding(.vertical, 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(books.filter { $0.hebrewAramaic != showGreek }) { book in
                            BookTile(book: book, heard: book.chapters.filter { states[$0.id]?.finished == true }.count,
                                     started: book.chapters.contains { states[$0.id] != nil && (states[$0.id]!.finished || states[$0.id]!.canResume) }) {
                                app.ui.paths[.bible, default: []].append(.bibleBook(book.number))
                            }
                        }
                    }
                } else if failed {
                    EmptyState(icon: "icloud.slash", title: t("bible_error"), message: "") {
                        Button(t("common_retry")) { Task { failed = await app.bible.load(language) == nil } }.foregroundStyle(c.accent)
                    }
                } else {
                    ProgressView().tint(c.accent).frame(maxWidth: .infinity).frame(height: 200)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(c.background.ignoresSafeArea())
        .task(id: language) {
            failed = false
            if app.bible.loadedBooks(language) == nil { failed = await app.bible.load(language) == nil }
        }
    }
}

private struct BibleContinueCard: View {
    let chapter: BibleChapter
    let position: Int64
    let all: [BibleChapter]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let started = all.contains { app.progress.states[$0.id] != nil }
        let playing = app.player.video?.id == chapter.id && app.player.isPlaying
        Button {
            if app.player.video?.id == chapter.id { app.player.togglePlay() } else { app.play(chapter.video, row: all.map(\.video)) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(t(started ? "bible_continue" : "bible_start").uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(c.accent)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chapter.video.title).font(.pTitleLarge).foregroundStyle(c.textPrimary)
                        let verse = chapter.verseAt(position)
                        Text(t("bible_verse_of", verse, chapter.verseCount) + (position > 0 ? " · " + formatTimeLeft(chapter.video.durationMs - position) : ""))
                            .font(.pBodySmall).foregroundStyle(c.textSecondary)
                    }
                    Spacer()
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 20)).foregroundStyle(c.onAccent)
                        .frame(width: 48, height: 48).background(c.accent, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .padding(.top, 6)
                if position > 0, chapter.video.durationMs > 0 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(c.surfaceHighest)
                            Capsule().fill(c.accent).frame(width: g.size.width * min(Double(position) / Double(chapter.video.durationMs), 1))
                        }
                    }
                    .frame(height: 4).padding(.top, 12)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .padding(.top, 8)
    }
}

private struct Stat: View {
    let value: String
    let of: String?
    let label: String
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value).font(.pTitleLarge).foregroundStyle(c.textPrimary)
                if let of { Text(of).font(.pBodySmall).foregroundStyle(c.textSecondary) }
            }
            Text(label).font(.pBodySmall).foregroundStyle(c.textSecondary)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct BookTile: View {
    let book: BibleBook
    let heard: Int
    let started: Bool
    let action: () -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(book.name).font(.pBody.weight(.semibold)).foregroundStyle(c.textPrimary).multilineTextAlignment(.center).lineLimit(2)
                Text(tp("bible_chapters", book.chapters.count)).font(.pLabelSmall).foregroundStyle(c.textMuted)
            }
            .padding(8)
            .frame(maxWidth: .infinity).frame(height: 72)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Group {
                    if heard == book.chapters.count { Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(c.success) }
                    else if started { ProgressRing(fraction: Double(heard) / Double(max(book.chapters.count, 1))).frame(width: 14, height: 14) }
                }
                .padding(8)
            }
        }
        .buttonStyle(PressStyle())
    }
}

struct ProgressRing: View {
    let fraction: Double
    @Environment(\.pocket) private var c
    var body: some View {
        ZStack {
            Circle().stroke(c.surfaceHighest, lineWidth: 2.5)
            Circle().trim(from: 0, to: max(fraction, 0.06)).stroke(c.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

/// One book: every chapter at a glance, the chapter to continue with, and "Download all".
/// Long-press a chapter for more (continue, start over, mark heard, download).
struct BibleBookView: View {
    let bookNumber: Int
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var confirmDownload = false

    var body: some View {
        let language = app.settings.current.bibleLanguageCode
        let books = app.bible.loadedBooks(language)
        if let books, let book = books.first(where: { $0.number == bookNumber }) {
            content(books, book)
        } else {
            ProgressView().tint(c.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                .task { _ = await app.bible.load(language) }
        }
    }

    private func content(_ books: [BibleBook], _ book: BibleBook) -> some View {
        let states = app.progress.states
        let all = books.flatMap(\.chapters).map(\.video)
        let heard = book.chapters.filter { states[$0.id]?.finished == true }.count
        let resume = BibleProgress.next(states, book.chapters)
        let nextBook = books.firstIndex(of: book).flatMap { books.indices.contains($0 + 1) ? books[$0 + 1].chapters.first : nil }
        let target = resume?.0 ?? nextBook ?? book.chapters[0]
        let label: String = {
            if let resume, resume.1 > 0 { return t("bible_continue_chapter", resume.0.chapter, formatTimeLeft(resume.0.video.durationMs - resume.1)) }
            if let resume { return t("bible_play_chapter", resume.0.chapter) }
            if let nextBook { return t("bible_next_book", nextBook.video.title) }
            return t("bible_play_chapter", 1)
        }()
        let allDownloaded = book.chapters.allSatisfy { app.downloads.items[$0.id] != nil }
        let missing = book.chapters.filter { app.downloads.items[$0.id] == nil }

        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(t("bible_book_progress", heard, book.chapters.count) + " · " + formatDuration(Double(book.durationMs) / 1000))
                        .font(.pBodySmall).foregroundStyle(c.textSecondary)
                    Spacer()
                    Button { confirmDownload = true } label: {
                        Label(t(allDownloaded ? "common_downloaded" : "bible_download_all"), systemImage: allDownloaded ? "checkmark.circle.fill" : "arrow.down.to.line")
                            .font(.pLabelLarge).foregroundStyle(allDownloaded ? c.textSecondary : c.accent)
                    }
                    .disabled(allDownloaded)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(c.surfaceHighest)
                        Capsule().fill(c.accent).frame(width: g.size.width * Double(heard) / Double(book.chapters.count))
                    }
                }
                .frame(height: 5)
                Button { app.play(target.video, row: all) } label: {
                    Label(label, systemImage: "play.fill").font(.pLabelLarge).foregroundStyle(c.onAccent).lineLimit(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).background(c.accent, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .padding(.vertical, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(book.chapters) { chapter in
                        ChapterTile(chapter: chapter, state: states[chapter.id], download: app.downloads.items[chapter.id],
                                    current: app.player.video?.id == chapter.id, playing: app.player.isPlaying) {
                            app.play(chapter.video, row: all)
                        }
                        .contextMenu { chapterMenu(chapter, states[chapter.id], all) }
                    }
                }
                HStack(spacing: 14) {
                    Legend(label: t("bible_legend_heard")) { RoundedRectangle(cornerRadius: 3).fill(c.accentSoft).frame(width: 12, height: 12) }
                    Legend(label: t("bible_legend_started")) { Capsule().fill(c.accent).frame(width: 12, height: 3) }
                    Legend(label: t("bible_legend_downloaded")) { Image(systemName: "arrow.down").font(.system(size: 10)).foregroundStyle(c.textMuted) }
                    Legend(label: t("bible_legend_playing")) { Image(systemName: "waveform").font(.system(size: 10)).foregroundStyle(c.accent) }
                }
                .padding(.top, 12)
                Text(t("bible_hold_hint")).font(.pBodySmall).foregroundStyle(c.textMuted)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .navigationTitle(book.name)
        .alert(t("bible_download_title", book.name), isPresented: $confirmDownload) {
            Button(t("common_download")) {
                let language = app.settings.current.bibleLanguageCode
                for ch in missing { if let q = ch.video.audioQuality { app.downloads.download(ch.video, quality: q, language: language) } }
            }
            Button(t("common_cancel"), role: .cancel) {}
        } message: {
            Text(t("bible_download_body", missing.count, formatBytes(missing.reduce(0) { $0 + ($1.video.files?.first?.filesize ?? 0) })))
        }
    }

    @ViewBuilder private func chapterMenu(_ chapter: BibleChapter, _ state: WatchState?, _ all: [Video]) -> some View {
        let video = chapter.video
        Text(state?.finished == true ? t("bible_status_heard")
             : state?.canResume == true ? t("bible_status_started", formatClock(state!.positionMs), formatClock(state!.durationMs))
             : t("bible_status_new"))
        if let state, state.canResume {
            Button { app.play(video, row: all) } label: { Label(t("bible_continue_from", formatClock(state.positionMs)), systemImage: "play.fill") }
            Button { app.play(video, row: all, fromStart: true) } label: { Label(t("bible_play_start"), systemImage: "arrow.counterclockwise") }
        } else {
            Button { app.play(video, row: all, fromStart: true) } label: { Label(t("common_play"), systemImage: "play.fill") }
        }
        if state?.finished == true {
            Button { app.progress.remove(video.id) } label: { Label(t("bible_mark_not_heard"), systemImage: "checkmark.circle.badge.xmark") }
        } else {
            Button { app.progress.markFinished(video) } label: { Label(t("bible_mark_heard"), systemImage: "checkmark") }
        }
        if let download = app.downloads.items[video.id] {
            Button(role: .destructive) { app.downloads.remove(video.id) } label: {
                Label(t(download.isDone ? "bible_remove_download" : "common_cancel_download"), systemImage: download.isDone ? "trash" : "xmark")
            }
        } else {
            Button {
                if let q = video.audioQuality { app.downloads.download(video, quality: q, language: app.settings.current.bibleLanguageCode) }
            } label: { Label(t("bible_download_chapter", formatBytes(video.files?.first?.filesize ?? 0)), systemImage: "arrow.down.circle") }
        }
    }
}

/// One chapter: heard (filled, ✓), played at all (brighter number), started (progress bar),
/// downloaded (small arrow), playing now (moving bars).
private struct ChapterTile: View {
    let chapter: BibleChapter
    let state: WatchState?
    let download: DownloadItem?
    let current: Bool
    let playing: Bool
    let action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        let heard = state?.finished == true
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(heard ? c.accentSoft : c.surfaceHigh)
                if current && playing {
                    Image(systemName: "waveform").font(.system(size: 17)).foregroundStyle(c.accent).symbolEffect(.variableColor.iterative)
                } else {
                    Text("\(chapter.chapter)").font(.system(size: 15, weight: current ? .bold : .regular))
                        .foregroundStyle(current ? c.accent : (state != nil ? c.textPrimary : c.textSecondary))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if heard { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(c.accent).padding(4) }
            }
            .overlay(alignment: .topLeading) {
                if let download {
                    Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold)).foregroundStyle(download.isDone ? c.textMuted : c.accent).padding(4)
                }
            }
            .overlay(alignment: .bottom) {
                if let state, state.canResume {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(c.surfaceHighest)
                            Capsule().fill(c.accent).frame(width: g.size.width * max(state.fraction, 0.05))
                        }
                    }
                    .frame(height: 3).padding(.horizontal, 6).padding(.bottom, 5)
                }
            }
        }
        .buttonStyle(PressStyle())
    }
}

private struct Legend<Swatch: View>: View {
    let label: String
    @ViewBuilder var swatch: () -> Swatch
    @Environment(\.pocket) private var c
    var body: some View {
        HStack(spacing: 5) {
            swatch()
            Text(label).font(.pBodySmall).foregroundStyle(c.textSecondary)
        }
    }
}

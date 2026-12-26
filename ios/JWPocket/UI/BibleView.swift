import SwiftUI

/// The Bible tab: carry on where you stopped, how far you've come in the current reading run, and the
/// books of the Hebrew-Aramaic and Greek Scriptures with their progress. While looking back (⋮ › Runs)
/// it shows a past run or a year instead, in its colour.
struct BibleView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var failed = false
    @State var greek: Int? = nil

    var body: some View {
        let language = app.settings.current.bibleLanguageCode
        let settings = app.settings.current
        let books = app.bible.loadedBooks(language)
        let states = app.progress.states
        let runs = app.runs.state
        let lens = GridLens.of(runs, app.ui.runs.view, c)
        let current = runs.current
        let all = (books ?? []).flatMap(\.chapters)
        let next = BibleProgress.next(states, all, runs.currentHeard)
        let heardWeek = current.map { runs.heardSince($0.id, nowMs() - 7 * 24 * 60 * 60_000) } ?? 0
        let showGreek = (greek ?? ((next?.0.book ?? 1) > 39 ? 1 : 0)) == 1
        let selection = Binding(get: { showGreek ? 1 : 0 }, set: { greek = $0 })
        // A new run is offered only twice: when the whole Bible is heard, and in January (once a year).
        let today = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        let year = today.year ?? 0
        let complete = current.map { runs.isComplete($0.id) && settings.runCompleteSeen != $0.id } ?? false
        let newYear = !complete && Self.offersNewYear(runs, settings, today.month ?? 0, year)
        let ink = runInk(lens.color, c)

        VStack(spacing: 0) {
            if !lens.isCurrent { PastBanner(lens: lens) }
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 4) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("nav_bible")).font(.pHeadline).foregroundStyle(c.textPrimary).accessibilityAddTraits(.isHeader)
                            Text(t("bible_translation")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                        }
                        Spacer()
                        BibleActions(tourTarget: true)
                    }
                    .padding(.top, lens.isCurrent ? 16 : 4)
                    .id(Self.top)
                    if let books {
                        // Looking back shows what was heard then; carrying on belongs to now.
                        if lens.isCurrent {
                            if complete, let current {
                                // Chapters marked by hand have no date: the last one heard with a date is the end.
                                CompleteCard(run: current, finishedAt: runs.lastHeardAt(current.id) ?? current.startedAt,
                                             onStart: { app.ui.runs.window = .newRun },
                                             onDismiss: { app.settings.update { $0.runCompleteSeen = current.id } })
                            } else if let next {
                                BibleContinueCard(chapter: next.0, position: next.1, all: all)
                            }
                            if newYear, let current {
                                NewYearCard(year: year, current: current, color: runs.nextColor(),
                                            onStart: { app.ui.runs.window = .newRun },
                                            onDismiss: { app.settings.update { $0.runOfferYear = year } })
                            }
                            HStack(spacing: 8) {
                                StatBox(value: "\(current.map { runs.count($0.id) } ?? 0)", ofTotal: true,
                                        label: current.map { t("runs_heard_label", $0.name) } ?? t("bible_heard"),
                                        dot: current.map { runColor($0.color) })
                                StatBox(value: "\(heardWeek)", label: t("bible_this_week"))
                            }
                            .padding(.top, 8)
                        } else {
                            PastStats(runs: runs, lens: lens).padding(.top, 8)
                        }
                        Segmented(options: [t("bible_hebrew"), t("bible_greek")], selected: selection).padding(.vertical, 4)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(books.filter { $0.hebrewAramaic != showGreek }) { book in
                                let heard = book.chapters.filter { lens.heard.contains($0.key) }.count
                                // Started chapters only count for the current run.
                                let started = heard > 0 || (lens.isCurrent && book.chapters.contains { states[$0.id]?.canResume == true })
                                BookTile(book: book, heard: heard, started: started, ink: ink) {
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
            // The guided tour lights ⋮, which is at the top of the page.
            .onChange(of: app.ui.tour) { _, step in if step == .menu { scroll.scrollTo(Self.top, anchor: .top) } }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(c.background.ignoresSafeArea())
        .task(id: language) {
            failed = false
            if app.bible.loadedBooks(language) == nil { failed = await app.bible.load(language) == nil }
        }
    }

    private static let top = "top"

    /// January, once a year: a run named after the new year, unless the current run began this year or one has its name.
    private static func offersNewYear(_ runs: RunsState, _ settings: Settings, _ month: Int, _ year: Int) -> Bool {
        guard let current = runs.current, month == 1, settings.runOfferYear != year else { return false }
        return RunsState.yearOf(current.startedAt) < year && !runs.runs.contains { $0.name == String(year) }
    }
}

/// The right side of every Bible screen's top: the Bible language chip ("SK") right next to ⋮, whose
/// menu has Reading cycles (past cycles and years) and History. [tourTarget]: the ⋮ the guided tour lights
/// (the Bible tab's first page).
struct BibleActions: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var tourTarget = false
    @State var languages = false

    var body: some View {
        let s = app.settings.current
        let code = s.bibleLanguageCode
        let language = app.languages.languages.first { $0.code == code }
        let short = String((language?.locale.flatMap { $0.isEmpty ? nil : $0 } ?? code).uppercased().prefix(5))
        let runs = app.runs.state
        let lens = GridLens.of(runs, app.ui.runs.view, c)
        // Under the title: what's inside and the current cycle; looking back, "Viewing 2025" instead.
        let viewing: String? = lens.run.map { t("runs_menu_viewing", $0.name) } ?? lens.year.map { t("runs_menu_viewing", String($0)) }
        let detail = viewing ?? [t("runs_menu_detail"), runs.current?.name].compactMap { $0 }.joined(separator: " · ")
        HStack(spacing: 0) {
            Button { languages = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "character.book.closed").font(.system(size: 13, weight: .medium)).foregroundStyle(c.textSecondary)
                    Text(short).font(.pLabelLarge.weight(.bold)).foregroundStyle(c.textPrimary).lineLimit(1)
                }
                .padding(.leading, 9).padding(.trailing, 11).frame(minHeight: 32)
                .background(c.surfaceHigh, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(t("bible_language_chip", language?.vernacular ?? app.languages.name(code)))
            Menu {
                Button { app.ui.runs.window = .picker } label: {
                    Label {
                        Text(t("runs_title"))
                        Text(detail)
                    } icon: { Image(systemName: "flag") }
                }
                Button { openHistory() } label: {
                    Label {
                        Text(t("library_history"))
                        Text(t("history_menu_detail"))
                    } icon: { Image(systemName: "clock.arrow.circlepath") }
                }
            } label: {
                // Upright, like the ⋮ the texts name ("⋮ › Reading cycles").
                Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).rotationEffect(.degrees(90)).foregroundStyle(c.textPrimary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(t("common_more"))
            .background {
                // Where ⋮ is on the screen, for the tour's spotlight.
                if tourTarget && app.ui.tour == .menu {
                    GeometryReader { g in
                        let frame = g.frame(in: .global)
                        Color.clear
                            .onAppear { app.ui.tourMenuFrame = frame }
                            .onChange(of: frame) { _, frame in app.ui.tourMenuFrame = frame }
                    }
                }
            }
        }
        .sheet(isPresented: $languages) { BibleLanguageSheet().pocketSheet(c) }
        // The list didn't load at start (offline): try again, so the chip shows "SK", not the JW code.
        .task { if app.languages.languages.isEmpty { app.languages.load(s.languageCode) } }
    }

    /// The Bible tab's History, Bible chapters only. Already open further back (a book opened from it): back to it.
    private func openHistory() {
        var path = app.ui.paths[.bible] ?? []
        if let i = path.firstIndex(of: .history(bibleOnly: true)) { path = Array(path.prefix(i + 1)) } else { path.append(.history(bibleOnly: true)) }
        app.ui.paths[.bible] = path
    }
}

/// Tap the chip: the Bible's language. The most used languages on top (the same counts as the subtitle
/// and player language lists) with the video language, so switching back and forth is two taps. Only
/// the Bible changes; heard chapters count in every language.
struct BibleLanguageSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pocket) private var c
    @State var query = ""
    /// The most used languages listed (besides the one read now and the video language).
    private let mostUsedShown = 3

    var body: some View {
        let s = app.settings.current
        // Sign languages have no Bible audio.
        let all = app.languages.languages.filter { !$0.isSignLanguage }
        let current = s.bibleLanguageCode
        let bible = { (code: String) in all.first { $0.code == code } }
        // The video language never counts (as in the player), but it's always one tap away.
        var mostUsed: [Language] = []
        for lang in s.languagesByUse.filter({ $0 != current }).compactMap(bible).prefix(mostUsedShown) + [bible(s.languageCode)].compactMap({ $0 })
        where lang.code != current && !mostUsed.contains(lang) { mostUsed.append(lang) }
        let q = normalizeText(query)
        let found = q.isEmpty ? all.filter { $0.code != current } : all.filter { normalizeText($0.vernacular).contains(q) || normalizeText($0.name).contains(q) }

        return NavigationStack {
            List {
                SwiftUI.Section {
                    Text(t("bible_language_note")).font(.pBody).foregroundStyle(c.textSecondary).listRowBackground(c.surface)
                }
                if q.isEmpty {
                    if let lang = bible(current) { row(lang, selected: true) }
                    if !mostUsed.isEmpty {
                        SwiftUI.Section(t("language_most_used")) { ForEach(mostUsed) { row($0, selected: false) } }
                    }
                }
                SwiftUI.Section(q.isEmpty ? t("language_all") : "") {
                    ForEach(found) { row($0, selected: $0.code == current) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(c.surface)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: t("search_languages"))
            .navigationTitle(t("bible_language_title"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
        .presentationBackground(c.surface)
    }

    private func row(_ lang: Language, selected: Bool) -> some View {
        Button { pick(lang) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang.vernacular.capitalized(with: L10n.locale)).font(.pBodyLarge).foregroundStyle(selected ? c.accent : c.textPrimary)
                    let detail = [lang.name != lang.vernacular ? lang.name : nil, lang.locale?.uppercased()].compactMap { $0 }.joined(separator: " · ")
                    if !detail.isEmpty { Text(detail).font(.pBodySmall).foregroundStyle(c.textMuted) }
                }
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(c.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(c.surface)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pick(_ lang: Language) {
        let before = app.settings.current
        dismiss()
        // Picking the language already followed (the video language) keeps it from now on, even when the videos change.
        if lang.code != before.bibleLanguage { app.settings.setBibleLanguage(lang.code) }
        if lang.code != before.bibleLanguageCode {
            app.snack(t("bible_language_changed", lang.vernacular), action: t("runs_undo")) { [app] in
                app.settings.update { $0.bibleLanguage = before.bibleLanguage; $0.languageUses = before.languageUses }
            }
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

private struct BookTile: View {
    let book: BibleBook
    let heard: Int
    let started: Bool
    let ink: Color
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
                    if heard == book.chapters.count { Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(ink) }
                    else if started { ProgressRing(fraction: Double(heard) / Double(max(book.chapters.count, 1)), color: ink).frame(width: 14, height: 14) }
                }
                .padding(8)
            }
        }
        .buttonStyle(PressStyle())
        // The check and the ring only show; VoiceOver says how far the book is in the run shown.
        .accessibilityValue(heard > 0 ? t("bible_book_progress", heard, book.chapters.count) : started ? t("bible_legend_started") : "")
    }
}

struct ProgressRing: View {
    let fraction: Double
    let color: Color
    @Environment(\.pocket) private var c
    var body: some View {
        ZStack {
            Circle().stroke(c.surfaceHighest, lineWidth: 2.5)
            Circle().trim(from: 0, to: max(fraction, 0.06)).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

/// One book: every chapter at a glance, the chapter to continue with, and "Download all".
/// Long-press a chapter for more (when it was heard in each run, continue, start over, mark heard, download).
struct BibleBookView: View {
    let bookNumber: Int
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @Environment(\.dismiss) private var dismiss
    @State var confirmDownload = false

    var body: some View {
        let language = app.settings.current.bibleLanguageCode
        let books = app.bible.loadedBooks(language)
        let lens = GridLens.of(app.runs.state, app.ui.runs.view, c)
        Group {
            if let books, let book = books.first(where: { $0.number == bookNumber }) {
                content(books, book, lens)
            } else {
                ProgressView().tint(c.accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task(id: language) {
                        // The Bible language (picked with the chip) has no audio for this book: back to the books.
                        if let loaded = await app.bible.load(language), !loaded.contains(where: { $0.number == bookNumber }) { dismiss() }
                    }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if !lens.isCurrent { PastBanner(lens: lens).background(c.background) } }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { BibleActions() } }
    }

    private func content(_ books: [BibleBook], _ book: BibleBook, _ lens: GridLens) -> some View {
        let states = app.progress.states
        let runs = app.runs.state
        let all = books.flatMap(\.chapters).map(\.video)
        let heard = book.chapters.filter { lens.heard.contains($0.key) }.count
        // Continue with what was heard last in this book (in the current run, also while looking back); once it's all heard, the next book.
        let resume = BibleProgress.next(states, book.chapters, runs.currentHeard)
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
        let fill = runFill(lens.color, c)
        let tick = runInk(lens.color, c)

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
                        Capsule().fill(lens.color).frame(width: g.size.width * Double(heard) / Double(book.chapters.count))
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
                        let state = states[chapter.id]
                        let isHeard = lens.heard.contains(chapter.key)
                        ChapterTile(chapter: chapter, heard: isHeard, fill: fill, tick: tick, heardLabel: lens.heardLabel,
                                    touched: state != nil || isHeard,
                                    // How far a started chapter got belongs to the current run.
                                    resumeFraction: lens.isCurrent && !isHeard && state?.canResume == true ? state?.fraction : nil,
                                    download: app.downloads.items[chapter.id],
                                    current: app.player.video?.id == chapter.id, playing: app.player.isPlaying) {
                            app.play(chapter.video, row: all)
                        }
                        .contextMenu { chapterMenu(chapter, state, all, runs) }
                    }
                }
                // One row when it fits; two when the run's name or the language makes it long.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { legendHeard(lens, fill); legendOthers() }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) { legendHeard(lens, fill); Legend(label: t("bible_legend_started")) { Capsule().fill(c.accent).frame(width: 12, height: 3) } }
                        HStack(spacing: 14) {
                            Legend(label: t("bible_legend_downloaded")) { Image(systemName: "arrow.down").font(.system(size: 10)).foregroundStyle(c.textMuted) }
                            Legend(label: t("bible_legend_playing")) { Image(systemName: "waveform").font(.system(size: 10)).foregroundStyle(c.accent) }
                        }
                    }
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

    private func legendHeard(_ lens: GridLens, _ fill: Color) -> some View {
        Legend(label: lens.heardLabel) { RoundedRectangle(cornerRadius: 3).fill(fill).frame(width: 12, height: 12) }
    }

    @ViewBuilder private func legendOthers() -> some View {
        Legend(label: t("bible_legend_started")) { Capsule().fill(c.accent).frame(width: 12, height: 3) }
        Legend(label: t("bible_legend_downloaded")) { Image(systemName: "arrow.down").font(.system(size: 10)).foregroundStyle(c.textMuted) }
        Legend(label: t("bible_legend_playing")) { Image(systemName: "waveform").font(.system(size: 10)).foregroundStyle(c.accent) }
    }

    /// Held chapter: when and in which language it was heard in each run, continue or start over, mark
    /// heard in the current run (or not heard, with Undo), download or remove.
    @ViewBuilder private func chapterMenu(_ chapter: BibleChapter, _ state: WatchState?, _ all: [Video], _ runs: RunsState) -> some View {
        let video = chapter.video
        let current = runs.current
        let heard = runs.currentHeard.contains(chapter.key)
        Text(status(heard, current, state))
        SwiftUI.Section(t("runs_heard_section")) {
            let history = runs.history(chapter.key)
            if history.isEmpty { Text(t("runs_not_heard_any")) }
            ForEach(history, id: \.0.id) { item in
                Text(item.0.name + " · " + heardDetail(item.1))
            }
        }
        if let state, state.canResume {
            Button { app.play(video, row: all) } label: { Label(t("bible_continue_from", formatClock(state.positionMs)), systemImage: "play.fill") }
            Button { app.play(video, row: all, fromStart: true) } label: { Label(t("bible_play_start"), systemImage: "arrow.counterclockwise") }
        } else {
            Button { app.play(video, row: all, fromStart: true) } label: { Label(t("common_play"), systemImage: "play.fill") }
        }
        if heard {
            Button {
                let undo = app.progress.markNotHeard(chapter.book, chapter.chapter)
                app.snack(t("runs_unmarked", video.title, current?.name ?? ""), action: t("runs_undo")) { [app] in app.progress.restore(undo) }
            } label: { Label(current.map { t("runs_mark_not_heard_in", $0.name) } ?? t("bible_mark_not_heard"), systemImage: "checkmark.circle.badge.xmark") }
        } else {
            Button {
                app.progress.markFinished(video)
                app.snack(t("runs_marked_by_hand", video.title))
            } label: { Label(current.map { t("runs_mark_heard_in", $0.name) } ?? t("bible_mark_heard"), systemImage: "checkmark") }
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

    /// "Heard in run 2026", "Started · 1:02 of 4:10", "Not heard yet in run 2026".
    private func status(_ heard: Bool, _ current: ReadingRun?, _ state: WatchState?) -> String {
        if heard, let current { return t("runs_heard_in", runLabel(current)) }
        if let state, state.canResume { return t("bible_status_started", formatClock(state.positionMs), formatClock(state.durationMs)) }
        if let current { return t("runs_not_heard_in", runLabel(current)) }
        return t("bible_status_new")
    }

    /// "3 Jan 2026 · English", or "marked by hand".
    private func heardDetail(_ mark: RunMark) -> String {
        guard let at = mark.heardAt else { return t("runs_by_hand") }
        // Without the language list (offline, first start) only a code like "E" is known: left out.
        let name = mark.language.isEmpty ? nil : app.languages.name(mark.language)
        return [RunDates.format(at, "dMMMyyyy"), name == mark.language ? nil : name?.capitalized(with: L10n.locale)].compactMap { $0 }.joined(separator: " · ")
    }
}

/// One chapter: heard (filled with [fill], [tick] ✓), played at all (brighter number), started
/// (progress bar), downloaded (small arrow), playing now (moving bars). VoiceOver gets "Chapter 3" and
/// each mark in words (colour is never the only sign).
private struct ChapterTile: View {
    let chapter: BibleChapter
    let heard: Bool
    let fill: Color
    let tick: Color
    let heardLabel: String
    let touched: Bool
    let resumeFraction: Double?
    let download: DownloadItem?
    let current: Bool
    let playing: Bool
    let action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(heard ? fill : c.surfaceHigh)
                if current && playing {
                    Image(systemName: "waveform").font(.system(size: 17)).foregroundStyle(c.accent).symbolEffect(.variableColor.iterative)
                } else {
                    Text("\(chapter.chapter)").font(.system(size: 15, weight: current ? .bold : .regular))
                        .foregroundStyle(current ? c.accent : (touched ? c.textPrimary : c.textSecondary))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if heard { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(tick).padding(4) }
            }
            .overlay(alignment: .topLeading) {
                if let download {
                    Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold)).foregroundStyle(download.isDone ? c.textMuted : c.accent).padding(4)
                }
            }
            .overlay(alignment: .bottom) {
                if let resumeFraction {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(c.surfaceHighest)
                            Capsule().fill(c.accent).frame(width: g.size.width * max(resumeFraction, 0.05))
                        }
                    }
                    .frame(height: 3).padding(.horizontal, 6).padding(.bottom, 5)
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(t("runs_chapter", chapter.chapter))
        .accessibilityValue([heard ? heardLabel : nil, resumeFraction != nil ? t("bible_legend_started") : nil,
                             download != nil ? t("bible_legend_downloaded") : nil, current && playing ? t("bible_legend_playing") : nil]
            .compactMap { $0 }.joined(separator: ", "))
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

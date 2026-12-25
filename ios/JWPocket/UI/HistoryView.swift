import SwiftUI

/// History's filters: everything, or one kind.
enum HistoryFilter: CaseIterable {
    case all, bible, videos, audio

    var label: String {
        switch self {
        case .all: return t("history_filter_all")
        case .bible: return t("nav_bible")
        case .videos: return t("browse_videos")
        case .audio: return t("browse_audio")
        }
    }

    func contains(_ kind: DownloadKind) -> Bool {
        switch self {
        case .all: return true
        case .bible: return kind == .bible
        case .videos: return kind == .videos
        case .audio: return kind == .music || kind == .dramas
        }
    }
}

/// Everything played (Bible chapters, videos, audio), newest first, by day. Kept until cleared. A tap
/// goes back to where it stopped: a Bible chapter plays on in its book, a video or song opens in the
/// player at that point. [bibleOnly]: opened from the Bible tab, only Bible chapters (no filters;
/// clearing takes out only them).
struct HistoryView: View {
    let bibleOnly: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var filter: HistoryFilter? = nil
    @State var query = ""
    @State var confirmClear = false

    var body: some View {
        let all = app.history.entries
        let entries = bibleOnly ? all.filter { $0.video.isBible } : all
        let chosen = filter ?? (bibleOnly ? .bible : .all)
        let q = normalizeText(query)
        let shown = entries.filter { chosen.contains(DownloadKind.of($0.video)) && (q.isEmpty || normalizeText($0.video.title).contains(q)) }
        // By day, newest day first (a time-zone change can mix their order).
        var days: [(Int, [HistoryEntry])] = []
        var at: [Int: Int] = [:]
        for entry in shown {
            if let i = at[entry.day] { days[i].1.append(entry) } else { at[entry.day] = days.count; days.append((entry.day, [entry])) }
        }
        let today = HistoryDay.of(nowMs())
        let yesterday = HistoryDay.before(today)
        let bibleTint = runColor(app.runs.state.current?.color ?? RunColors.first)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if entries.isEmpty {
                    if bibleOnly {
                        EmptyState(icon: "clock.arrow.circlepath", title: t("history_bible_empty_title"), message: t("history_bible_empty_body")).padding(.top, 40)
                    } else {
                        EmptyState(icon: "clock.arrow.circlepath", title: t("history_empty_title"), message: t("history_empty_body")) {
                            Button(t("library_bible_open")) { app.ui.open(.bible) }.foregroundStyle(c.accent)
                        }
                        .padding(.top, 40)
                    }
                } else {
                    // From the Bible tab there is only the Bible: no filters.
                    if !bibleOnly {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(HistoryFilter.allCases, id: \.self) { f in
                                    let selected = chosen == f
                                    Button { filter = f } label: {
                                        HStack(spacing: 4) {
                                            if selected { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                                            Text(f.label).font(.pLabelLarge)
                                        }
                                        .foregroundStyle(selected ? c.textPrimary : c.textSecondary)
                                        .padding(.horizontal, 12).frame(minHeight: 34)
                                        .background(selected ? c.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 8))
                                        .overlay { if !selected { RoundedRectangle(cornerRadius: 8).stroke(c.outline, lineWidth: 1) } }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 4)
                        }
                    }
                    if shown.isEmpty {
                        Text(t("history_nothing_found")).font(.pBody).foregroundStyle(c.textSecondary).padding(.horizontal, 16).padding(.vertical, 24)
                    }
                    ForEach(days, id: \.0) { item in
                        DayHeader(day: item.0, today: today, yesterday: yesterday)
                        ForEach(item.1) { entry in
                            HistoryRow(entry: entry, bibleTint: bibleTint, showKind: !bibleOnly) { open(entry) }
                                .contextMenu {
                                    Button(role: .destructive) { app.history.remove(entry) } label: { Label(t("details_remove_history"), systemImage: "trash") }
                                }
                        }
                    }
                }
            }
            .padding(.bottom, 16)
        }
        .searchable(text: $query, prompt: t("history_search"))
        .navigationTitle(t("library_history"))
        .toolbar {
            if bibleOnly {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(t("library_history")).font(.pTitleSmall).foregroundStyle(c.textPrimary)
                        Text(t("history_bible_subtitle")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { confirmClear = true } label: {
                        Label(t(bibleOnly ? "history_clear_bible" : "library_clear_history"), systemImage: "trash")
                    }
                    .disabled(entries.isEmpty)
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(c.textPrimary)
                }
                .accessibilityLabel(t("common_more"))
            }
        }
        .alert(t(bibleOnly ? "history_clear_bible_title" : "library_clear_history_title"), isPresented: $confirmClear) {
            Button(t("library_clear_history_confirm"), role: .destructive) { if bibleOnly { app.history.clearBible() } else { app.history.clear() } }
            Button(t("common_cancel"), role: .cancel) {}
        } message: {
            Text(t(bibleOnly ? "history_clear_bible_message" : "history_clear_message"))
        }
    }

    /// Back where it stopped that day (from the start when it was played to the end).
    private func open(_ entry: HistoryEntry) {
        let video = entry.video
        let startAt = entry.state.finished ? 0 : entry.state.positionMs
        guard let chapter = ChapterRef.of(video) else {
            app.player.play(video, row: [video], startAt: startAt)
            app.ui.details = nil
            app.ui.expanded = true
            return
        }
        // On in the Bible: the chapter plays (the mini player shows it) in its book, when the Bible tab is
        // in that language (otherwise its book there would show another chapter).
        app.player.playChapter(video, startAt: startAt)
        guard chapter.language == app.settings.current.bibleLanguageCode else { return }
        // From the Bible tab's own History, Back from the book returns to it; from Library's, to the Bible tab's start.
        var path = bibleOnly ? (app.ui.paths[.bible] ?? []) : []
        path.append(.bibleBook(chapter.book))
        app.ui.paths[.bible] = path
        app.ui.tab = .bible
    }
}

/// "Today", "Yesterday · Wed 23 Dec", "Mon 21 Dec", "Fri 12 Dec 2025".
private struct DayHeader: View {
    let day: Int
    let today: Int
    let yesterday: Int
    @Environment(\.pocket) private var c

    var body: some View {
        let ms = Int64(HistoryDay.date(day).timeIntervalSince1970 * 1000)
        let label: String = {
            if day == today { return t("history_today") }
            if day == yesterday { return t("history_yesterday") + " · " + RunDates.format(ms, "EEEdMMM") }
            return RunDates.format(ms, day / 10_000 == today / 10_000 ? "EEEdMMM" : "EEEdMMMyyyy")
        }()
        Text(label.uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(c.textMuted)
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One thing played: what it is, how far it got that day, and when. Hold it to take that day's entry out.
private struct HistoryRow: View {
    let entry: HistoryEntry
    let bibleTint: Color
    let showKind: Bool
    let action: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    /// Its verses, once that language's Bible is loaded (until then the row shows the time).
    @State var chapter: BibleChapter?

    var body: some View {
        let state = entry.state
        let video = entry.video
        let kind = DownloadKind.of(video)
        let whereText: String = {
            if state.finished { return t(kind == .bible ? "history_heard_end" : "history_played_end") }
            if let chapter { return t("history_stopped_verse", chapter.verseAt(state.positionMs), formatTimeLeft(state.remainingMs)) }
            return t("history_stopped_at", formatClock(state.positionMs), formatClock(state.durationMs))
        }()
        let kindLabel: String = {
            switch kind {
            case .bible: return t("nav_bible")
            case .videos: return t("history_kind_video")
            case .music: return t("audio_music")
            case .dramas: return t("history_kind_drama")
            }
        }()
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(kind == .bible ? bibleTint.opacity(0.16) : c.surfaceHigh)
                    if kind == .bible {
                        Image(systemName: "book.fill").font(.system(size: 17)).foregroundStyle(runInk(bibleTint, c)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let url = video.thumbnailUrl {
                        RemoteImage(url: url, maxPoints: 64).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: kind == .dramas ? "headphones" : "music.note").font(.system(size: 17)).foregroundStyle(c.textSecondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if !state.finished && state.fraction > 0 {
                        GeometryReader { g in Rectangle().fill(c.accent).frame(width: g.size.width * max(state.fraction, 0.05), height: 3).frame(maxHeight: .infinity, alignment: .bottom) }
                    }
                }
                .frame(width: 64, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.title).font(.pBodyLarge.weight(.semibold)).foregroundStyle(c.textPrimary).lineLimit(1)
                    // Only Bible chapters in the Bible tab's History: no need to say so on every row.
                    Text(showKind ? "\(kindLabel) · \(whereText)" : whereText).font(.pBodySmall).lineLimit(1)
                        .foregroundStyle(state.finished ? c.success : c.textSecondary)
                }
                Spacer(minLength: 8)
                Text(Date(timeIntervalSince1970: Double(state.updatedAt) / 1000), style: .time).font(.pBodySmall).foregroundStyle(c.textMuted)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: video.id) {
            guard kind == .bible else { return }
            chapter = app.bible.chapter(video.id)
            if chapter == nil { chapter = await app.bible.chapterOf(video) }
        }
    }
}

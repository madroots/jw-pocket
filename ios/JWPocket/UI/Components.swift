import SwiftUI

// MARK: - Video pictures and marks

/// 16:9 thumbnail with duration, progress and download marks.
struct Thumbnail<Overlay: View>: View {
    let video: Video
    var showDuration = true
    var corner: CGFloat = 10
    var maxPoints: CGFloat = 260
    @ViewBuilder var overlay: () -> Overlay
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        // Only this video's mark: saving what's playing every few seconds redraws its own
        // thumbnails, not every row in every tab.
        let watch = app.progress.mark(video.id)
        let download = app.downloads.items[video.id]
        ZStack {
            c.surfaceHigh
            if video.thumbnailUrl == nil && video.isAudio {
                Image(systemName: video.isBible ? "book" : "music.note").font(.system(size: 26)).foregroundStyle(c.textMuted)
            } else {
                RemoteImage(url: video.thumbnailUrl, maxPoints: maxPoints)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(alignment: .bottomTrailing) {
            if showDuration, video.duration != nil {
                Text(formatDuration(video.duration)).font(.pLabelSmall).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(c.scrim, in: RoundedRectangle(cornerRadius: 4)).padding(6)
            }
        }
        .overlay(alignment: .topTrailing) {
            if let download { DownloadBadge(item: download).padding(6) }
            else if watch.finished {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 22, height: 22).background(c.scrim, in: Circle()).padding(6)
                    .accessibilityLabel(t("common_watched"))
            }
        }
        .overlay(alignment: .bottom) {
            if let fraction = watch.fraction { ProgressLine(fraction: fraction) }
        }
        .overlay { overlay() }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

extension Thumbnail where Overlay == EmptyView {
    init(video: Video, showDuration: Bool = true, corner: CGFloat = 10, maxPoints: CGFloat = 260) {
        self.init(video: video, showDuration: showDuration, corner: corner, maxPoints: maxPoints) { EmptyView() }
    }
}

struct ProgressLine: View {
    let fraction: Double
    var height: CGFloat = 3
    @Environment(\.pocket) private var c
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Color.white.opacity(0.4)
                c.accent.frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// Small round mark: downloaded (check), downloading (ring), paused, waiting or failed.
struct DownloadBadge: View {
    let item: DownloadItem
    var size: CGFloat = 24
    @Environment(\.pocket) private var c
    var body: some View {
        ZStack {
            Circle().fill(c.scrim)
            switch item.status {
            case .done:
                Image(systemName: "checkmark.circle.fill").resizable().foregroundStyle(c.success).padding(2)
                    .accessibilityLabel(t("common_downloaded"))
            case .downloading, .queued:
                Circle().stroke(Color.white.opacity(0.27), lineWidth: 2.5).padding(3)
                Circle().trim(from: 0, to: max(item.progress, 0.03)).stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(3)
            case .waiting:
                Image(systemName: "clock").font(.system(size: size * 0.5)).foregroundStyle(.white)
            case .paused:
                Image(systemName: "pause.fill").font(.system(size: size * 0.45)).foregroundStyle(.white)
            case .failed:
                Image(systemName: "exclamationmark.circle").font(.system(size: size * 0.6)).foregroundStyle(c.error)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: item.progress)
    }
}

// MARK: - Cards and rows

/// Long-press menu of a video: play, favorite, download, share (iPhones show options on a long
/// press where the Android app starts playing; Play is the first option).
struct VideoMenu: ViewModifier {
    let video: Video
    let row: [Video]
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { app.play(video, row: row) } label: { Label(t("common_play"), systemImage: "play.fill") }
            if !video.isBible {
                Button { app.favorites.toggle(video) } label: {
                    app.favorites.contains(video.id) ? Label(t("common_saved"), systemImage: "heart.fill") : Label(t("common_favorite"), systemImage: "heart")
                }
            }
            if app.downloads.items[video.id] == nil {
                let s = app.settings.current
                if let q = video.audioQuality ?? s.downloadQuality.flatMap({ video.qualities.contains($0) ? $0 : nil }) {
                    Button { app.downloads.downloadAsHeard(video, quality: q, language: s.languageCode) } label: {
                        Label(t("common_download"), systemImage: "arrow.down.circle")
                    }
                } else if !video.qualities.isEmpty {
                    // "Ask every time" (or the set quality isn't there): pick it here, as in the details.
                    Menu {
                        ForEach(video.qualities.reversed(), id: \.self) { q in
                            Button { app.downloads.downloadAsHeard(video, quality: q, language: s.languageCode) } label: {
                                Text(q)
                                if let size = video.file(q)?.filesize { Text(formatBytes(size)) }
                            }
                        }
                    } label: { Label(t("common_download"), systemImage: "arrow.down.circle") }
                }
            }
            if let url = video.shareUrl(app.settings.current.languageCode).flatMap(URL.init(string:)) {
                ShareLink(item: url, message: Text(video.title)) { Label(t("common_share"), systemImage: "square.and.arrow.up") }
            }
        }
    }
}

extension View {
    func videoMenu(_ video: Video, row: [Video]) -> some View { modifier(VideoMenu(video: video, row: row)) }
}

/// Grid/row card: thumbnail and two lines of title. Tap opens the details.
struct VideoCard: View {
    let video: Video
    let row: [Video]
    var width: CGFloat? = 168
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        Button { app.openDetails(video, row: row) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Thumbnail(video: video)
                Text(video.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading).padding(.horizontal, 2)
            }
            .frame(width: width)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .videoMenu(video, row: row)
    }
}

/// Continue Watching card: bigger, with time left and a play button. Tap resumes.
struct ContinueCard: View {
    let video: Video
    let remainingMs: Int64
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        Button { app.play(video, row: row) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Thumbnail(video: video, showDuration: false, corner: 12, maxPoints: 320) {
                    Image(systemName: "play.fill").font(.system(size: 22)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(c.scrim, in: Circle())
                        .accessibilityLabel(t("common_resume"))
                }
                .padding(.bottom, 6)
                Text(video.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(1)
                Text(formatTimeLeft(remainingMs)).font(.pBodySmall).foregroundStyle(c.textSecondary)
            }
            .frame(width: 260)
        }
        .buttonStyle(PressStyle())
        .videoMenu(video, row: row)
    }
}

/// List row: thumbnail left, title and a detail line right.
struct VideoListItem<Trailing: View>: View {
    let video: Video
    let row: [Video]
    var detail: String? = nil
    var onTap: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        HStack(spacing: 12) {
            Button { (onTap ?? { app.openDetails(video, row: row) })() } label: {
                HStack(spacing: 12) {
                    Thumbnail(video: video, corner: 8, maxPoints: 140).frame(width: 132)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                        let line = detail ?? formatDuration(video.duration)
                        if !line.isEmpty { Text(line).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            trailing()
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .videoMenu(video, row: row)
    }
}

extension VideoListItem where Trailing == EmptyView {
    init(video: Video, row: [Video], detail: String? = nil, onTap: (() -> Void)? = nil) {
        self.init(video: video, row: row, detail: detail, onTap: onTap) { EmptyView() }
    }
}

struct SectionHeader: View {
    let title: String
    var onSeeAll: (() -> Void)? = nil
    var seeAllText: String? = nil
    var icon: String? = nil
    @Environment(\.pocket) private var c

    var body: some View {
        let content = HStack(spacing: 10) {
            if let icon { Image(systemName: icon).font(.system(size: 18)).foregroundStyle(c.textSecondary) }
            Text(title).font(.pTitleLarge).foregroundStyle(c.textPrimary).lineLimit(1)
            Spacer()
            if onSeeAll != nil {
                Text(seeAllText ?? t("common_see_all")).font(.pLabelLarge).foregroundStyle(c.textSecondary)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(c.textSecondary)
            }
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.top, 20).padding(.bottom, 10)
        if let onSeeAll {
            Button(action: onSeeAll) { content.contentShape(Rectangle()) }.buttonStyle(.plain)
        } else { content }
    }
}

/// A titled horizontal row of video cards.
struct VideoRow: View {
    let title: String
    let videos: [Video]
    var onSeeAll: (() -> Void)? = nil
    var icon: String? = nil
    var seeAllText: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: title, onSeeAll: onSeeAll, seeAllText: seeAllText, icon: icon)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(videos) { VideoCard(video: $0, row: videos) }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

/// Grey blocks shown while a row loads.
struct PlaceholderRow: View {
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 6).fill(c.surfaceHigh).frame(width: 140, height: 20)
            HStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 10).fill(c.surface).frame(width: 168, height: 94.5) }
            }
        }
        .padding(.leading, 16).padding(.top, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}

struct EmptyState<Action: View>: View {
    let icon: String
    let title: String
    let message: String
    @ViewBuilder var action: () -> Action
    @Environment(\.pocket) private var c

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon).font(.system(size: 30)).foregroundStyle(c.textSecondary)
                .frame(width: 72, height: 72).background(c.surfaceHigh, in: Circle())
            Text(title).font(.pTitleMedium).foregroundStyle(c.textPrimary).padding(.top, 16)
            if !message.isEmpty {
                Text(message).font(.pBody).foregroundStyle(c.textSecondary).multilineTextAlignment(.center).padding(.top, 6)
            }
            action().padding(.top, 16)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

extension EmptyState where Action == EmptyView {
    init(icon: String, title: String, message: String) { self.init(icon: icon, title: title, message: message) { EmptyView() } }
}

/// Category picture with its name over a dark fade.
struct CategoryTile: View {
    let category: Category
    var action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                c.surfaceHigh
                RemoteImage(url: category.imageUrl, maxPoints: 220)
                LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.87), location: 1)], startPoint: .top, endPoint: .bottom)
                Text(category.name).font(.pTitleSmall).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(10)
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// A gentle squeeze on press, the iPhone's way of saying "tapped".
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Segmented

/// Two or more choices on a quiet track: a pill springs under the chosen one, which gets a small
/// accent dot (the Android app's own switcher).
struct Segmented: View {
    let options: [String]
    @Binding var selected: Int
    @Namespace var ns
    @Environment(\.pocket) private var c

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let chosen = i == selected
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.62)) { selected = i }
                } label: {
                    HStack(spacing: 7) {
                        Circle().fill(c.accent).frame(width: 6, height: 6).scaleEffect(chosen ? 1 : 0.01).opacity(chosen ? 1 : 0)
                        Text(options[i]).font(.pLabelLarge).foregroundStyle(chosen ? c.textPrimary : c.textSecondary)
                            .multilineTextAlignment(.center).lineLimit(3)
                        Color.clear.frame(width: 6, height: 6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 10).padding(.horizontal, 10)
                    .background {
                        if chosen {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.surfaceHighest)
                                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "thumb", in: ns)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(4)
        .background(c.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Pills, choices

/// The player's action pills.
struct Pill: View {
    let icon: String
    let label: String
    var highlighted = false
    var action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(highlighted ? c.accent : c.textPrimary)
                Text(label).font(.pLabelLarge).foregroundStyle(c.textPrimary).lineLimit(1)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(highlighted ? c.accentSoft : c.surfaceHigh, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// A sheet of choices with a title and an optional note.
struct ChoiceSheet<Content: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var content: () -> Content
    @Environment(\.pocket) private var c

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let note { Text(note).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 24).padding(.bottom, 8) }
                    content()
                }
                .padding(.bottom, 16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .background(c.surface)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(c.surface)
    }
}

struct ChoiceRow<Trailing: View>: View {
    let label: String
    let selected: Bool
    var detail: String? = nil
    var action: () -> Void
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.pBodyLarge).foregroundStyle(selected ? c.accent : c.textPrimary)
                    if let detail { Text(detail).font(.pBodySmall).foregroundStyle(c.textSecondary) }
                }
                Spacer()
                trailing()
                if selected { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(c.accent) }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension ChoiceRow where Trailing == EmptyView {
    init(label: String, selected: Bool, detail: String? = nil, action: @escaping () -> Void) {
        self.init(label: label, selected: selected, detail: detail, action: action) { EmptyView() }
    }
}

/// A small round sample of a theme (background with its accent).
struct ThemeSwatch: View {
    let palette: PocketPalette
    @Environment(\.pocket) private var c
    var body: some View {
        Circle().fill(palette.background).frame(width: 28, height: 28)
            .overlay(Circle().fill(palette.accent).frame(width: 12, height: 12))
            .overlay(Circle().stroke(c.surfaceHighest, lineWidth: 1))
    }
}

/// Fades the bottom of a picture into a colour.
func bottomFade(_ color: Color) -> LinearGradient {
    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.4), location: 0.55), .init(color: color, location: 1)], startPoint: .top, endPoint: .bottom)
}

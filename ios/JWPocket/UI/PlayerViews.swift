import AVKit
import SwiftUI

/// Hosts the player's single picture view; it moves here when this surface appears.
struct VideoSurface: UIViewRepresentable {
    let player: PlayerEngine

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {
        let pv = player.playerView
        if pv.superview !== v {
            pv.removeFromSuperview()
            pv.frame = v.bounds
            pv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            v.addSubview(pv)
        }
    }

    static func dismantleUIView(_ v: UIView, coordinator: ()) {
        for sub in v.subviews { sub.removeFromSuperview() }
    }
}

/// The subtitle line over the video. The app draws the WebVTT lines itself (with the size set
/// in Settings), so they show only in the app's own player views: picture-in-picture and
/// AirPlay show the bare picture without them. Showing them there would need the subtitles
/// inside the stream (AVPlayer legible tracks), which progressive MP4 links don't have.
struct SubtitleOverlay: View {
    let cue: String?
    let scale: Double
    var body: some View {
        VStack {
            Spacer()
            if let cue {
                Text(cue).font(.system(size: 15 * scale, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                    .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Shown instead of the picture in Listen mode (and for audio): the blurred poster with moving
/// sound bars and, unless compact, the subtitle line.
struct ListenVisual: View {
    let video: Video
    let playing: Bool
    var cue: String? = nil
    var compact = false
    var subtitleScale: Double = 1
    @Environment(\.pocket) private var c

    var body: some View {
        ZStack {
            Color.black
            RemoteImage(url: video.posterUrl ?? video.thumbnailUrl, maxPoints: compact ? 120 : 400).blur(radius: compact ? 6 : 20)
            LinearGradient(colors: [.black.opacity(0.45), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 16) {
                SoundBars(playing: playing, bars: compact ? 5 : 9, color: c.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 26 : 72)
                    .padding(.horizontal, compact ? 18 : 0)
                    .frame(maxWidth: compact ? .infinity : 160)
                if !compact, let cue {
                    Text(cue).font(.system(size: 17 * subtitleScale, weight: .semibold)).foregroundStyle(.white)
                        .multilineTextAlignment(.center).lineLimit(3).shadow(color: .black, radius: 3, y: 1)
                }
            }
            .padding(.horizontal, compact ? 6 : 24)
        }
        .clipped()
    }
}

/// Rounded bars that rise and fall in a seamless loop while playing and settle when paused.
struct SoundBars: View {
    let playing: Bool
    let bars: Int
    let color: Color

    var body: some View {
        TimelineView(.animation(paused: !playing)) { context in
            Canvas { ctx, size in
                let loop = 7.0
                let time = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop) / loop * 2 * .pi
                let level = playing ? 1.0 : 0.15
                let gap = size.width / CGFloat(bars * 2 - 1)
                for i in 0..<bars {
                    let wave = 0.5 + 0.28 * sin(time * Double(3 + i % 4) + Double(i) * 1.7) + 0.22 * sin(time * Double(5 + i % 5) + Double(i) * 0.9)
                    let envelope = 0.55 + 0.45 * sin(.pi * (Double(i) + 0.5) / Double(bars))
                    let h = max(size.height * (0.12 + 0.88 * min(max(wave, 0), 1) * envelope * level), size.height * 0.08)
                    let rect = CGRect(x: CGFloat(i) * gap * 2, y: (size.height - h) / 2, width: gap, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: gap / 2), with: .color(color))
                }
            }
        }
        .animation(.easeOut(duration: 0.45), value: playing)
    }
}

// MARK: - Mini player

/// The minimized player above the tab bar: the video keeps playing in it.
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let p = app.player
        if let video = p.video {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack {
                        Color.black
                        if !video.isAudio && !p.idle && !p.listening { VideoSurface(player: p) }
                        if !video.isAudio && p.idle { RemoteImage(url: video.thumbnailUrl, maxPoints: 120) }
                        if p.listening || video.isAudio { ListenVisual(video: video, playing: p.playWhenReady && !p.ended, compact: true) }
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(height: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title ?? video.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(1)
                        Text(status(p)).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button { p.togglePlay() } label: {
                        Image(systemName: p.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20)).foregroundStyle(c.textPrimary).frame(width: 40, height: 44)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(t(p.isPlaying ? "common_pause" : "common_play"))
                    if p.hasNext {
                        Button { p.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 18)).foregroundStyle(c.textPrimary).frame(width: 36, height: 44) }
                            .accessibilityLabel(t("player_next"))
                    }
                    Button { p.stop() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(c.textPrimary).frame(width: 40, height: 44) }
                        .accessibilityLabel(t("player_close"))
                        .padding(.trailing, 4)
                }
                ProgressLine(fraction: p.progress, height: 2)
            }
            .background(c.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { app.ui.expanded = true }
            .gesture(DragGesture(minimumDistance: 20).onEnded { v in if v.translation.height < -30 { app.ui.expanded = true } })
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
    }

    private func status(_ p: PlayerEngine) -> String {
        let fromDownload = p.fromDownload && app.downloads.isDownloaded(p.video?.id ?? "")
        if p.error != nil { return t("player_status_error") }
        if p.buffering && p.playWhenReady { return t("player_status_loading") }
        if p.isPlaying { return t(fromDownload ? "player_status_playing_offline" : "player_status_playing") }
        if p.ended { return t("player_status_finished") }
        return t("player_status_paused")
    }
}

// MARK: - Full player

enum PlayerSheet: String, Identifiable { case language, subtitles, quality, speed, sleep; var id: String { rawValue } }

/// The full player. Portrait: video on top, then controls, actions and Up next. Full screen:
/// the video turns sideways and fills the screen. Swipe down shrinks it to the mini player.
struct FullPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var sheet: PlayerSheet? = nil
    @State var moment = false
    @State var savedClip: Clip? = nil
    @State var drag: CGFloat = 0

    var body: some View {
        let p = app.player
        Group {
            if let video = p.video {
                GeometryReader { g in
                    if app.ui.fullscreen || g.size.width > g.size.height {
                        fullscreen(video)
                    } else {
                        portrait(video)
                            .offset(y: max(drag, 0))
                    }
                }
            }
        }
        .background((app.ui.fullscreen ? Color.black : c.background).ignoresSafeArea())
        .sheet(item: $sheet) { s in sheetView(s).environment(\.pocket, c) }
        .fullScreenCover(isPresented: $moment) {
            if let video = p.video {
                ClipEditorView(video: video) { clip in moment = false; savedClip = clip } onClose: { moment = false }
                    .environment(\.pocket, c)
            }
        }
        .sheet(item: $savedClip) { clip in ClipShareSheet(clip: clip, justSaved: true).environment(\.pocket, c) }
        .statusBarHidden(app.ui.fullscreen)
        .persistentSystemOverlays(app.ui.fullscreen ? .hidden : .automatic)
    }

    private func collapse() {
        if app.ui.fullscreen { setFullscreen(false) }
        app.ui.expanded = false
        drag = 0
    }

    private func setFullscreen(_ on: Bool) {
        app.ui.fullscreen = on
        OrientationLock.set(landscape: on)
    }

    private func portrait(_ video: Video) -> some View {
        let p = app.player
        let fromDownload = p.fromDownload && app.downloads.isDownloaded(video.id)
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Button { collapse() } label: { Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold)).foregroundStyle(c.textPrimary).frame(width: 48, height: 44) }
                        .accessibilityLabel(t("player_minimize"))
                    Spacer()
                    VStack(spacing: 1) {
                        Text(t("player_now_playing")).font(.pLabelSmall).foregroundStyle(c.textSecondary)
                        Text(video.isBible ? t("bible_translation") : fromDownload ? t("player_from_downloads") : video.isAudio ? t("player_streaming") : (p.quality ?? t("player_streaming")))
                            .font(.pBodySmall).foregroundStyle(c.textSecondary)
                    }
                    Spacer()
                    if !video.isAudio && p.pictureInPictureSupported {
                        Button { p.startPictureInPicture() } label: { Image(systemName: "pip.enter").font(.system(size: 19)).foregroundStyle(c.textPrimary).frame(width: 48, height: 44) }
                            .accessibilityLabel(t("player_picture_in_picture"))
                    } else { Color.clear.frame(width: 48, height: 44) }
                }
                .padding(.horizontal, 4)
                if !video.isBible {
                    ZStack {
                        Color.black
                        if !video.isAudio { VideoSurface(player: p) }
                        if p.listening || video.isAudio {
                            ListenVisual(video: video, playing: p.playWhenReady && !p.ended, cue: p.cue, subtitleScale: app.settings.current.subtitleScale)
                        } else if !video.isAudio {
                            SubtitleOverlay(cue: p.cue, scale: app.settings.current.subtitleScale)
                        }
                        if !video.isAudio { VideoOverlay(fullscreen: false) { setFullscreen(true) } onSubtitles: { sheet = .subtitles } onQuality: { sheet = .quality } }
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                }
            }
            .gesture(DragGesture()
                .onChanged { drag = $0.translation.height }
                .onEnded { v in
                    if v.translation.height > 120 || v.predictedEndTranslation.height > 300 { collapse() }
                    else { withAnimation(.spring()) { drag = 0 } }
                })

            if video.isBible {
                BiblePlayerBody(video: video, onSheet: { sheet = $0 }, onMoment: { moment = true })
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        NowPlayingInfo(onSheet: { sheet = $0 }, onMoment: { moment = true })
                        if p.queue.count > 1 {
                            HStack(spacing: 8) {
                                Image(systemName: "list.bullet").foregroundStyle(c.textSecondary)
                                Text(t(app.settings.current.autoplayNext ? "player_up_next" : "player_in_this_list")).font(.pTitleMedium).foregroundStyle(c.textPrimary)
                            }
                            .padding(.leading, 20).padding(.top, 20).padding(.bottom, 8)
                            ForEach(Array(p.queue.enumerated()), id: \.element.video.id) { index, req in
                                let current = index == p.queueIndex
                                Button { p.playQueueItem(index) } label: {
                                    HStack(spacing: 12) {
                                        Thumbnail(video: req.video, corner: 8, maxPoints: 120).frame(width: 112)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(req.video.title).font(.pBody).foregroundStyle(current ? c.accent : c.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
                                            Text(formatDuration(req.video.duration)).font(.pBodySmall).foregroundStyle(c.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 20).padding(.vertical, 8)
                                    .background(current ? c.surface : .clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer().frame(height: 24)
                    }
                }
            }
        }
    }

    private func fullscreen(_ video: Video) -> some View {
        let p = app.player
        return ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(player: p).ignoresSafeArea()
            if p.listening {
                ListenVisual(video: video, playing: p.playWhenReady && !p.ended, cue: p.cue, subtitleScale: app.settings.current.subtitleScale * 1.25).ignoresSafeArea()
            } else {
                SubtitleOverlay(cue: p.cue, scale: app.settings.current.subtitleScale * 1.25)
            }
            VideoOverlay(fullscreen: true, title: p.title ?? video.title, onFullscreen: { setFullscreen(false) },
                         onSubtitles: { sheet = .subtitles }, onQuality: { sheet = .quality })
        }
    }

    @ViewBuilder private func sheetView(_ s: PlayerSheet) -> some View {
        let p = app.player
        let settings = app.settings.current
        if let video = p.video {
            switch s {
            case .language:
                LanguageSheet(libraryLanguageName: app.languages.name(settings.languageCode),
                              others: SubtitleRepository.otherLanguages(video, own: settings.languageCode, languages: app.languages.languages, pinned: settings.pinnedLanguages),
                              pinned: settings.mostUsedLanguages, selected: p.spokenLanguage,
                              onPick: { p.setSpokenLanguage($0); sheet = nil })
            case .subtitles:
                let heard = p.spokenLanguage ?? settings.languageCode
                SubtitleSheet(ownLanguageName: (p.spokenLanguage != nil || video.subtitleUrl != nil) ? app.languages.name(heard) : nil,
                              others: SubtitleRepository.otherLanguages(video, own: heard, languages: app.languages.languages, pinned: settings.pinnedLanguages),
                              pinned: settings.mostUsedLanguages, selected: p.subtitleChoice, showingLanguage: p.subtitleLanguage,
                              onPick: { p.setSubtitles($0); sheet = nil })
            case .quality:
                QualitySheet(video: video, title: t("player_quality"), selected: p.quality,
                             downloaded: app.downloads.get(video.id).flatMap { $0.isDone ? $0.quality : nil }, showAuto: true) { q in
                    p.setQuality(q); sheet = nil
                }
            case .speed:
                SpeedSheet(selected: p.speed) { p.setSpeed($0); sheet = nil }
            case .sleep:
                SleepSheet(active: p.sleepAt != nil) { p.setSleepTimer($0); sheet = nil }
            }
        }
    }
}

/// Title, seek bar, big transport buttons and the action pills.
private struct NowPlayingInfo: View {
    let onSheet: (PlayerSheet) -> Void
    let onMoment: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let p = app.player
        if let video = p.video {
            VStack(alignment: .leading, spacing: 0) {
                Text(p.title ?? video.title).font(.pTitleLarge).foregroundStyle(c.textPrimary).lineLimit(2).padding(.top, 16)
                Text([formatDuration(video.duration), p.quality ?? "", p.spokenLanguage.map(app.languages.name) ?? video.publishedDate ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.top, 4)
                SeekBar().padding(.top, 8)
                TransportRow(previousLabel: t("player_previous"), nextLabel: t("player_next"),
                             backIcon: "gobackward.10", forwardIcon: "goforward.10",
                             onBack: { p.seekBy(-10_000) }, onForward: { p.seekBy(10_000) })
                    .padding(.bottom, 16)
                if let missing = p.spokenMissing {
                    Text(t("player_language_missing", app.languages.name(missing), app.languages.name(app.settings.current.languageCode)))
                        .font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.bottom, 8)
                }
                if p.subtitleMissing, let asked = p.subtitleChoice, asked != Settings.subtitlesOff {
                    Text(t("player_subtitles_missing", app.languages.name(asked))).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.bottom, 8)
                }
                LanguageTipCard().padding(.bottom, 12)
                PlayerActions(onSheet: onSheet, onMoment: onMoment)
                if let error = p.error, !error.isEmpty {
                    Text(error).font(.pBody).foregroundStyle(c.error).padding(.top, 12)
                }
            }
            .padding(.horizontal, 20)
            .animation(.easeInOut, value: app.tips.tip)
        }
    }
}

/// Previous, back, play/pause (big), forward, next.
struct TransportRow: View {
    let previousLabel: String
    let nextLabel: String
    let backIcon: String
    let forwardIcon: String
    let onBack: () -> Void
    let onForward: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let p = app.player
        HStack {
            Spacer()
            Button { p.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 24)) }
                .disabled(!p.hasPrevious).accessibilityLabel(previousLabel)
            Spacer()
            Button(action: onBack) { Image(systemName: backIcon).font(.system(size: 26)) }
            Spacer()
            Button { p.togglePlay() } label: {
                ZStack {
                    Circle().fill(c.textPrimary)
                    if p.buffering && p.playWhenReady { ProgressView().tint(c.background).controlSize(.large) }
                    else {
                        Image(systemName: p.ended ? "arrow.counterclockwise" : p.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30)).foregroundStyle(c.background)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 68, height: 68)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(t(p.isPlaying ? "common_pause" : "common_play"))
            Spacer()
            Button(action: onForward) { Image(systemName: forwardIcon).font(.system(size: 26)) }
            Spacer()
            Button { p.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 24)) }
                .disabled(!p.hasNext).accessibilityLabel(nextLabel)
            Spacer()
        }
        .foregroundStyle(c.textPrimary)
        .sensoryFeedback(.impact(weight: .light), trigger: p.isPlaying)
    }
}

/// The row of action pills: language, subtitles, quality, Listen, download, favorite, speed,
/// sleep timer, share. Audio has no picture: no subtitles, quality, Listen or "share a moment".
struct PlayerActions: View {
    let onSheet: (PlayerSheet) -> Void
    let onMoment: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var confirmRemove = false
    @State var confirmReplace = false

    var body: some View {
        let p = app.player
        let s = app.settings.current
        if let video = p.video {
            let audio = video.isAudio
            // A video has one download; it counts here only when it's in the language heard now.
            let saved = app.downloads.items[video.id]
            let download = saved.flatMap { $0.spoken == p.spokenLanguage ? $0 : nil }
            let startDownload: () -> Void = {
                // The quality set for downloads, else the one playing (not Listen's
                // smallest), as a file this video really has.
                let wanted = s.downloadQuality ?? (p.listening ? nil : p.quality)
                if let q = video.audioQuality ?? video.file(wanted)?.label {
                    app.downloads.downloadAsPlaying(video, quality: q, language: s.languageCode, spoken: p.spokenLanguage)
                }
            }
            let shareUrl = video.shareUrl(s.languageCode).flatMap(URL.init(string:))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !video.isBible, (video.availableLanguages ?? []).contains(where: { $0 != s.languageCode }), app.subtitles.supportsOtherLanguages(video) {
                        Pill(icon: "character.bubble", label: app.languages.name(p.spokenLanguage ?? s.languageCode), highlighted: p.spokenLanguage != nil) { onSheet(.language) }
                    }
                    if !audio {
                        let cc = p.subtitleLanguage
                        Pill(icon: cc != nil ? "captions.bubble.fill" : "captions.bubble", label: cc.map(app.languages.name) ?? t("player_subtitles_off"), highlighted: cc != nil) { onSheet(.subtitles) }
                        Pill(icon: "sparkles.tv", label: p.quality ?? t("player_quality")) { onSheet(.quality) }
                        if !p.fromDownload {
                            Pill(icon: "headphones", label: t("listen_button"), highlighted: p.listening) { p.setListen(!p.listenByHand) }
                        }
                    }
                    if let download {
                        if download.isDone {
                            Pill(icon: "checkmark.circle.fill", label: audio ? t("common_downloaded") : t("player_pill_downloaded", download.quality), highlighted: true) { confirmRemove = true }
                        } else {
                            Pill(icon: "arrow.down.to.line", label: t("player_pill_download_progress", Int(download.progress * 100), formatBytes(download.totalBytes))) { confirmRemove = true }
                        }
                    } else {
                        Pill(icon: "arrow.down.to.line", label: t("common_download")) {
                            if saved != nil { confirmReplace = true } else { startDownload() }
                        }
                    }
                    if !video.isBible {
                        let fav = app.favorites.contains(video.id)
                        Pill(icon: fav ? "heart.fill" : "heart", label: t(fav ? "common_saved" : "common_favorite"), highlighted: fav) { app.favorites.toggle(video) }
                    }
                    Pill(icon: "gauge.with.dots.needle.67percent", label: p.speed == 1 ? t("player_speed") : "\(p.speed.formatted())×", highlighted: p.speed != 1) { onSheet(.speed) }
                    Pill(icon: "moon.zzz", label: sleepLabel(p.sleepAt), highlighted: p.sleepAt != nil) { onSheet(.sleep) }
                    if shareUrl != nil || !audio {
                        Menu {
                            if let shareUrl {
                                ShareLink(item: shareUrl, message: Text(video.title)) { Label(t("share_video"), systemImage: "link") }
                            }
                            if !audio { Button(action: onMoment) { Label(t("share_moment"), systemImage: "scissors") } }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .medium))
                                Text(t("common_share")).font(.pLabelLarge)
                            }
                            .foregroundStyle(c.textPrimary)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(c.surfaceHigh, in: Capsule())
                        }
                    }
                }
            }
            .alert(t(download?.isDone == true ? "player_remove_download_title" : "player_cancel_download_title"), isPresented: $confirmRemove) {
                Button(t(download?.isDone == true ? "player_remove_download_confirm" : "common_cancel_download"), role: .destructive) { app.downloads.remove(video.id) }
                Button(t("player_keep_download"), role: .cancel) {}
            } message: {
                Text(download?.isDone == true ? t("player_remove_download_message", formatBytes(download?.totalBytes ?? 0)) : t("player_cancel_download_message"))
            }
            .alert(t("player_replace_download_title"), isPresented: $confirmReplace) {
                Button(t("player_replace_download_confirm")) { startDownload() }
                Button(t("player_keep_download"), role: .cancel) {}
            } message: {
                Text(t("player_replace_download_message",
                       app.languages.name(saved?.spoken ?? saved?.language ?? s.languageCode),
                       app.languages.name(p.spokenLanguage ?? s.languageCode)))
            }
        }
    }

    private func sleepLabel(_ at: Int64?) -> String {
        guard let at else { return t("player_sleep_timer") }
        if at < 0 { return t("player_sleep_after_video") }
        return tp("player_sleep_minutes_left", max(Int((at - nowMs()) / 60_000), 1))
    }
}

/// Seek bar with elapsed and total time; dragging previews the time and seeks on release.
struct SeekBar: View {
    var light = false
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var dragging: Double? = nil

    var body: some View {
        let p = app.player
        let duration = max(p.durationMs, 1)
        let shown = dragging ?? p.progress
        VStack(spacing: 2) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(light ? Color.white.opacity(0.33) : c.surfaceHighest).frame(height: 4)
                    Capsule().fill(c.accent).frame(width: g.size.width * shown, height: 4)
                    Circle().fill(light ? .white : c.textPrimary).frame(width: dragging != nil ? 18 : 12, height: dragging != nil ? 18 : 12)
                        .offset(x: g.size.width * shown - (dragging != nil ? 9 : 6))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in dragging = min(max(v.location.x / g.size.width, 0), 1) }
                    .onEnded { _ in
                        if let d = dragging { p.seek(to: Int64(d * Double(duration))) }
                        dragging = nil
                    })
            }
            .frame(height: 28)
            HStack {
                Text(formatClock(Int64(shown * Double(duration)))).monospacedDigit()
                Spacer()
                Text(formatClock(p.durationMs)).monospacedDigit()
            }
            .font(.pLabelSmall).foregroundStyle(light ? .white : c.textSecondary)
        }
        .accessibilityElement()
        .accessibilityLabel(formatClock(p.positionMs))
        .accessibilityAdjustableAction { dir in p.seekBy(dir == .increment ? 10_000 : -10_000) }
    }
}

/// Over the video: tap to show the controls, which hide by themselves while playing. Portrait
/// shows only the full-screen button; full screen has the whole set, and a double-tap on a
/// side skips 10 seconds.
struct VideoOverlay: View {
    let fullscreen: Bool
    var title: String? = nil
    let onFullscreen: () -> Void
    let onSubtitles: () -> Void
    let onQuality: () -> Void
    @Environment(AppModel.self) private var app
    @State var visible = true
    @State var touch = 0

    var body: some View {
        let p = app.player
        GeometryReader { g in
            ZStack {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { location in
                        guard fullscreen else { return }
                        p.seekBy(location.x < g.size.width / 2 ? -10_000 : 10_000)
                        visible = true; touch += 1
                    }
                    .onTapGesture { withAnimation { visible.toggle() }; touch += 1 }
                if p.buffering && p.playWhenReady && !(visible && fullscreen) { ProgressView().tint(.white).controlSize(.large).allowsHitTesting(false) }
                if visible { controls(p).transition(.opacity) }
            }
        }
        .task(id: "\(visible)|\(p.isPlaying)|\(touch)") {
            guard visible, p.isPlaying else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { visible = false }
        }
    }

    @ViewBuilder private func controls(_ p: PlayerEngine) -> some View {
        if !fullscreen {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Button(action: onFullscreen) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(.black.opacity(0.4), in: Circle())
                    }
                    .accessibilityLabel(t("player_full_screen"))
                    .padding(8)
                }
            }
        } else {
            ZStack {
                Color.black.opacity(0.47).allowsHitTesting(false)
                VStack {
                    HStack(spacing: 4) {
                        Button(action: onFullscreen) { Image(systemName: "chevron.down").frame(width: 44, height: 44) }.accessibilityLabel(t("player_exit_full_screen"))
                        Text(title ?? "").font(.pTitleMedium).lineLimit(1)
                        Spacer()
                        Button { touch += 1; onSubtitles() } label: { Image(systemName: p.subtitleLanguage != nil ? "captions.bubble.fill" : "captions.bubble").frame(width: 44, height: 44) }
                            .accessibilityLabel(t("player_subtitles"))
                        Button { touch += 1; onQuality() } label: { Image(systemName: "sparkles.tv").frame(width: 44, height: 44) }
                            .accessibilityLabel(t("player_quality"))
                    }
                    .padding(8)
                    Spacer()
                    HStack(spacing: 40) {
                        Button { touch += 1; p.previous() } label: { Image(systemName: "backward.end.fill").font(.system(size: 28)) }
                        Button { touch += 1; p.seekBy(-10_000) } label: { Image(systemName: "gobackward.10").font(.system(size: 28)) }
                        Button { touch += 1; p.togglePlay() } label: {
                            Image(systemName: p.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 34))
                                .frame(width: 64, height: 64).background(.white.opacity(0.2), in: Circle())
                        }
                        Button { touch += 1; p.seekBy(10_000) } label: { Image(systemName: "goforward.10").font(.system(size: 28)) }
                        Button { touch += 1; p.next() } label: { Image(systemName: "forward.end.fill").font(.system(size: 28)) }.disabled(!p.hasNext)
                    }
                    Spacer()
                    HStack {
                        SeekBar(light: true)
                        Button(action: onFullscreen) { Image(systemName: "arrow.down.right.and.arrow.up.left").frame(width: 44, height: 44) }
                            .accessibilityLabel(t("player_exit_full_screen"))
                    }
                    .padding(.horizontal, 16).padding(.bottom, 8)
                }
                .foregroundStyle(.white)
            }
        }
    }
}

// MARK: - Bible player

/// The full player for a Bible chapter: the words follow the reading verse by verse, tap a verse
/// to jump to it, and the buttons step a verse or a chapter back and forward.
struct BiblePlayerBody: View {
    let video: Video
    let onSheet: (PlayerSheet) -> Void
    let onMoment: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var chapter: BibleChapter? = nil
    @State var verses: [Int: String]? = nil
    @State var intro: Video? = nil
    @State var textSize: Int64? = nil
    @State var textFailed = false

    var body: some View {
        let p = app.player
        let bible = app.bible
        let verse = chapter?.verseAt(p.positionMs) ?? 1
        let book = chapter.flatMap { ch in bible.loadedBooks(ch.language)?.first { $0.number == ch.book } }
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(video.title).font(.pHeadlineSmall).foregroundStyle(c.textPrimary)
                if let chapter, let book {
                    Text(t("bible_chapter_of", chapter.chapter, book.chapters.count) + " · " + t("bible_verse_of", verse, chapter.verseCount))
                        .font(.pBodySmall).foregroundStyle(c.textSecondary).monospacedDigit()
                }
                if let intro, let chapter {
                    Button { p.playIntroduction(intro, language: chapter.language) } label: {
                        Label([intro.title, formatDuration(intro.duration)].filter { !$0.isEmpty }.joined(separator: " · "), systemImage: "play.rectangle")
                            .font(.pLabelMedium).foregroundStyle(c.textMuted).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.top, 12)

            ZStack {
                if let chapter, let verses {
                    VerseList(chapter: chapter, verses: verses, current: verse) { v in if let start = chapter.startOf(v) { p.seek(to: start) } }
                } else {
                    VStack(spacing: 0) {
                        Text(t("bible_verse").uppercased(with: L10n.locale)).font(.pLabelMedium).foregroundStyle(c.textSecondary)
                        Text("\(verse)").font(.system(size: 64, weight: .light)).foregroundStyle(c.textPrimary).contentTransition(.numericText())
                        if let language = chapter?.language {
                            if bible.textDownloading == language {
                                HStack(spacing: 8) {
                                    ProgressView().tint(c.accent)
                                    Text(t("bible_text_loading")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                                }
                                .padding(.top, 16)
                            } else if !bible.hasText(language) {
                                Button { Task { textFailed = !(await bible.downloadText(language)) } } label: {
                                    Text(t("bible_text_get")).font(.pLabelLarge).foregroundStyle(c.accent)
                                        .padding(.horizontal, 16).padding(.vertical, 10).background(c.accentSoft, in: Capsule())
                                }
                                .padding(.top, 16)
                                if let textSize { Text(t("bible_text_size", formatBytes(textSize))).font(.pBodySmall).foregroundStyle(c.textMuted).padding(.top, 6) }
                                if textFailed { Text(t("bible_text_failed")).font(.pBodySmall).foregroundStyle(c.error).multilineTextAlignment(.center).padding(.top, 6) }
                            }
                        }
                    }
                    .padding(24)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 0) {
                SeekBar()
                TransportRow(previousLabel: t("bible_prev_chapter"), nextLabel: t("bible_next_chapter"),
                             backIcon: "backward.fill", forwardIcon: "forward.fill",
                             onBack: { if let chapter, let to = previousVerse(chapter, p.positionMs) { p.seek(to: to) } },
                             onForward: { if let chapter, let n = chapter.nextVerse(verse), let to = chapter.startOf(n) { p.seek(to: to) } })
                PlayerActions(onSheet: onSheet, onMoment: onMoment).padding(.top, 8)
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .task(id: video.id) {
            chapter = bible.chapter(video.id)
            if chapter == nil { chapter = await bible.chapterOf(video) }
            guard let chapter else { return }
            verses = await bible.verseText(chapter)
            intro = await bible.introduction(chapter.language, chapter.book)
            // The text downloads by itself where data is free; on mobile data it waits for a tap.
            if !bible.hasText(chapter.language) {
                if !app.network.metered {
                    textFailed = !(await bible.downloadText(chapter.language))
                } else {
                    textSize = await bible.textSize(chapter.language)
                }
            }
        }
        .task(id: "\(video.id)|\(bible.textVersion)") {
            if let chapter { verses = await bible.verseText(chapter) }
        }
    }

    /// Back to the start of this verse, or to the previous one when it just began.
    private func previousVerse(_ chapter: BibleChapter, _ position: Int64) -> Int64? {
        let current = chapter.verseAt(position)
        guard let start = chapter.startOf(current) else { return 0 }
        if position - start > 1_500 { return start }
        return chapter.verses.last { $0.startMs < start }?.startMs ?? 0
    }
}

/// The chapter's verses; the one being read is bright and kept in view, the rest dimmed.
private struct VerseList: View {
    let chapter: BibleChapter
    let verses: [Int: String]
    let current: Int
    let onPick: (Int) -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        let numbers = verses.keys.sorted()
        // Verses the audio reads together with the current one.
        let until = chapter.nextVerse(current) ?? Int.max
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(numbers, id: \.self) { n in
                        let reading = n >= current && n < until
                        Button { onPick(n) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                Text("\(n)").font(.pLabelMedium).foregroundStyle(reading ? c.accent : c.textMuted).frame(width: 28, alignment: .leading)
                                Text(verses[n] ?? "").font(reading ? .system(.title3).weight(.medium) : .pBodyLarge)
                                    .foregroundStyle(reading ? c.textPrimary : c.textMuted).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 6).padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(n)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .onChange(of: current, initial: true) { _, v in
                let target = numbers.last { $0 < v } ?? v
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: .top) }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: current)
    }
}

import AVKit
import SwiftUI

private let maxClipMs: Int64 = 5 * 60_000
private let minClipMs: Int64 = 500
private let padMs: Int64 = 250
private let nudgeMs: Int64 = 250

/// "Share a moment": set the start and end with the handles on the trim bar (or tap the first
/// and last subtitle line), preview, and make a short MP4 kept in Library › Clips.
struct ClipEditorView: View {
    let video: Video
    let onCreated: (Clip) -> Void
    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var startMs: Int64 = 0
    @State var endMs: Int64 = 0
    @State var cues: [Cue] = []
    @State var firstCue: Int? = nil
    @State var lastCue: Int? = nil
    @State var withSubtitles = true
    @State var making: Double? = nil
    @State var failed = false
    @State var preview = AVPlayer()
    @State var previewEnd: Any? = nil

    var body: some View {
        let duration = max(app.player.durationMs, video.durationMs)
        let tooLong = endMs - startMs > maxClipMs
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VideoPlayer(player: preview)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { playPreview() }
                    Text(firstCue == nil ? t("moment_hint_range") : t("moment_hint")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                    TrimBar(startMs: $startMs, endMs: $endMs, duration: duration) { firstCue = nil; lastCue = nil; seekPreview(startMs) }
                    HStack {
                        Nudge(label: t("clip_start"), ms: startMs) { d in
                            startMs = min(max(startMs + d, max(endMs - maxClipMs, 0)), endMs - minClipMs); firstCue = nil; seekPreview(startMs)
                        }
                        Spacer()
                        Text(t("clip_length", clipTime(endMs - startMs))).font(.pLabelLarge).foregroundStyle(tooLong ? c.error : c.textSecondary)
                        Spacer()
                        Nudge(label: t("clip_end"), ms: endMs) { d in
                            endMs = max(min(endMs + d, min(startMs + maxClipMs, duration)), startMs + minClipMs); lastCue = nil
                        }
                    }
                    if tooLong { Text(t("moment_too_long", Int(maxClipMs / 60_000))).font(.pBodySmall).foregroundStyle(c.error) }
                    if !cues.isEmpty {
                        Toggle(t("moment_subtitles"), isOn: $withSubtitles).tint(c.accent).font(.pBodyLarge)
                    }
                    Text(t("editor_sentences")).font(.pTitleMedium).foregroundStyle(c.textPrimary).padding(.top, 8)
                    if cues.isEmpty {
                        Text(t("editor_no_sentences")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(nearbyCues(), id: \.self) { i in
                                let chosen = firstCue.map { f in i >= f && i <= (lastCue ?? f) } ?? false
                                Button { pickCue(i) } label: {
                                    HStack(alignment: .top) {
                                        Text(clipTime(cues[i].startMs)).font(.pLabelSmall).monospacedDigit().foregroundStyle(c.textMuted).frame(width: 52, alignment: .leading)
                                        Text(cues[i].text).font(.pBody).foregroundStyle(chosen ? c.textPrimary : c.textSecondary).multilineTextAlignment(.leading)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8)
                                    .background(chosen ? c.accentSoft : c.surface, in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if failed { Text(t("moment_failed")).font(.pBodySmall).foregroundStyle(c.error) }
                }
                .padding(16)
            }
            .background(c.background.ignoresSafeArea())
            .navigationTitle(t("moment_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("common_cancel"), action: onClose).disabled(making != nil) }
                ToolbarItem(placement: .confirmationAction) {
                    if let making { Text(t("moment_creating", Int(making * 100))).font(.pLabelLarge) }
                    else { Button(t("moment_create")) { create() }.disabled(tooLong).fontWeight(.semibold) }
                }
            }
        }
        .task { await setUp() }
        .onDisappear { preview.pause() }
    }

    private func setUp() async {
        app.player.pause()
        let position = app.player.positionMs
        startMs = max(position - 10_000, 0)
        endMs = max(position, startMs + 5_000)
        cues = app.player.currentCues
        if let url = sourceURL() {
            preview.replaceCurrentItem(with: AVPlayerItem(url: url))
            seekPreview(startMs)
        }
    }

    private func sourceURL() -> URL? {
        if let local = app.downloads.localURL(video.id) { return local }
        return video.file(app.player.quality ?? app.settings.current.streamQuality)?.progressiveDownloadURL.flatMap(URL.init(string:))
    }

    private func seekPreview(_ ms: Int64) {
        preview.seek(to: CMTime(value: ms, timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func playPreview() {
        seekPreview(startMs)
        if let previewEnd { preview.removeTimeObserver(previewEnd) }
        let player = preview
        previewEnd = preview.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(value: endMs, timescale: 1000))], queue: .main) { player.pause() }
        preview.play()
    }

    /// Lines around the selection, so the list stays short.
    private func nearbyCues() -> [Int] {
        let from = startMs - 60_000, to = endMs + 60_000
        return cues.indices.filter { cues[$0].endMs >= from && cues[$0].startMs <= to }
    }

    /// The first tap sets the first sentence, the second the last one.
    private func pickCue(_ i: Int) {
        if firstCue == nil || lastCue != nil { firstCue = i; lastCue = nil }
        else if let f = firstCue { if i < f { firstCue = i; lastCue = f } else { lastCue = i } }
        let f = firstCue ?? i, l = lastCue ?? f
        startMs = max(cues[f].startMs - padMs, 0)
        endMs = cues[l].endMs + padMs
        seekPreview(startMs)
    }

    private func create() {
        guard let url = sourceURL() else { failed = true; return }
        failed = false
        making = 0
        let shareUrl = video.shareUrl(app.settings.current.languageCode)
        let subtitles = withSubtitles ? cues : []
        Task {
            do {
                let clip = try await ClipMaker.make(source: url, video: video, startMs: startMs, endMs: endMs, cues: subtitles, withSubtitles: withSubtitles && !cues.isEmpty,
                                                    store: app.clips, shareUrl: shareUrl) { p in Task { @MainActor in making = p } }
                making = nil
                onCreated(clip)
            } catch {
                making = nil
                failed = true
            }
        }
    }
}

/// "1:42.3"
func clipTime(_ ms: Int64) -> String {
    let tenths = (ms % 1000) / 100
    return formatClock(ms) + ".\(tenths)"
}

/// The stretch of video around the selection with two handles.
private struct TrimBar: View {
    @Binding var startMs: Int64
    @Binding var endMs: Int64
    let duration: Int64
    let onChange: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        // About three times the selection, between one and six minutes.
        let span = min(max((endMs - startMs) * 3, 60_000), min(360_000, max(duration, 1)))
        let center = (startMs + endMs) / 2
        let from = min(max(center - span / 2, 0), max(duration - span, 0))
        GeometryReader { g in
            let w = g.size.width
            let x: (Int64) -> CGFloat = { CGFloat(Double($0 - from) / Double(span)) * w }
            let ms: (CGFloat) -> Int64 = { from + Int64(Double(min(max($0, 0), w)) / Double(w) * Double(span)) }
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(c.surfaceHigh)
                Rectangle().fill(c.accentSoft).frame(width: max(x(endMs) - x(startMs), 2)).offset(x: x(startMs))
                handle.offset(x: x(startMs) - 8)
                    .gesture(DragGesture().onChanged { v in
                        startMs = min(max(ms(v.location.x), max(endMs - maxClipMs, 0)), endMs - minClipMs); onChange()
                    })
                handle.offset(x: x(endMs) - 8)
                    .gesture(DragGesture().onChanged { v in
                        endMs = max(min(ms(v.location.x), min(startMs + maxClipMs, duration)), startMs + minClipMs); onChange()
                    })
            }
        }
        .frame(height: 48)
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 4).fill(c.accent).frame(width: 16, height: 48)
            .overlay(Capsule().fill(c.onAccent.opacity(0.8)).frame(width: 3, height: 18))
    }
}

/// "Start 1:42.3" with arrows that move it a quarter of a second.
private struct Nudge: View {
    let label: String
    let ms: Int64
    let move: (Int64) -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        HStack(spacing: 4) {
            Button { move(-nudgeMs) } label: { Image(systemName: "chevron.left").frame(width: 28, height: 36) }
            VStack(spacing: 0) {
                Text(label).font(.pLabelSmall).foregroundStyle(c.textSecondary)
                Text(clipTime(ms)).font(.pLabelLarge).monospacedDigit().foregroundStyle(c.textPrimary)
            }
            Button { move(nudgeMs) } label: { Image(systemName: "chevron.right").frame(width: 28, height: 36) }
        }
        .foregroundStyle(c.accent)
    }
}

/// Share a clip: for personal sharing only, optionally with a link to the whole video.
struct ClipShareSheet: View {
    let clip: Clip
    var justSaved = false
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @Environment(\.dismiss) private var dismiss
    @State var withLink = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(t("clip_share_title")).font(.pTitleLarge).foregroundStyle(c.textPrimary)
            if justSaved { Label(t("clip_saved"), systemImage: "checkmark.circle.fill").font(.pBody).foregroundStyle(c.success) }
            Text(t("clip_share_warning")).font(.pBody).foregroundStyle(c.textSecondary)
            if clip.videoUrl != nil { Toggle(t("clip_share_link"), isOn: $withLink).tint(c.accent) }
            if let file = app.clips.shareFile(clip) {
                let text = withLink ? [clip.title, clip.videoUrl ?? ""].filter { !$0.isEmpty }.joined(separator: "\n") : clip.title
                ShareLink(item: file, message: Text(text)) {
                    Label(t("clip_share_action"), systemImage: "square.and.arrow.up").font(.pTitleMedium).foregroundStyle(c.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 50).background(c.accent, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Button(t("common_close")) { dismiss() }.frame(maxWidth: .infinity).foregroundStyle(c.textSecondary)
        }
        .padding(24)
        .presentationDetents([.medium])
        .presentationBackground(c.surface)
    }
}

/// Library overview: saved clips side by side; a tap plays one.
struct ClipsRow: View {
    let clips: [Clip]
    @State var playing: Clip? = nil
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(clips) { clip in
                    Button { playing = clip } label: { ClipTile(clip: clip).frame(width: 168) }.buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
        }
        .fullScreenCover(item: $playing) { ClipPlayer(clip: $0) }
    }
}

private struct ClipTile: View {
    let clip: Clip
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                c.surfaceHigh
                if let image = UIImage(contentsOfFile: app.clips.thumbnailURL(clip).path) { Image(uiImage: image).resizable().scaledToFill() }
                Text(formatClock(clip.durationMs)).font(.pLabelSmall).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(c.scrim, in: RoundedRectangle(cornerRadius: 4)).padding(6)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(clip.title).font(.pBody).foregroundStyle(c.textPrimary).lineLimit(2).multilineTextAlignment(.leading)
        }
    }
}

/// Plays a saved clip full screen on its own player; the main video pauses meanwhile.
private struct ClipPlayer: View {
    let clip: Clip
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var player: AVPlayer? = nil
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white).frame(width: 40, height: 40).background(.black.opacity(0.5), in: Circle())
            }
            .padding(16)
        }
        .onAppear {
            app.player.pause()
            let p = AVPlayer(url: app.clips.videoURL(clip))
            player = p
            p.play()
        }
        .onDisappear { player?.pause() }
    }
}

/// Library › Clips: newest first; long-press to share or delete.
struct LibraryClipsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var playing: Clip? = nil
    @State var sharing: Clip? = nil
    @State var deleting: Clip? = nil

    var body: some View {
        let clips = app.clips.clips
        ScrollView {
            LazyVStack(spacing: 0) {
                if clips.isEmpty { EmptyState(icon: "scissors", title: t("clips_empty_title"), message: t("clips_empty_body")) }
                ForEach(clips) { clip in
                    HStack(spacing: 12) {
                        Button { playing = clip } label: {
                            HStack(spacing: 12) {
                                ClipTile(clip: clip).frame(width: 132)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(formatClock(clip.startMs) + " – " + formatClock(clip.endMs)).font(.pBodySmall).foregroundStyle(c.textSecondary)
                                    Text(Date(timeIntervalSince1970: Double(clip.createdAt) / 1000).formatted(date: .abbreviated, time: .shortened))
                                        .font(.pBodySmall).foregroundStyle(c.textMuted)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)
                        Menu {
                            Button { sharing = clip } label: { Label(t("clip_share_action"), systemImage: "square.and.arrow.up") }
                            Button(role: .destructive) { deleting = clip } label: { Label(t("clip_delete"), systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis").foregroundStyle(c.textSecondary).frame(width: 44, height: 44) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
            }
        }
        .navigationTitle(t("library_clips"))
        .fullScreenCover(item: $playing) { ClipPlayer(clip: $0) }
        .sheet(item: $sharing) { ClipShareSheet(clip: $0).environment(\.pocket, c) }
        .alert(t("clip_delete_title"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(t("clip_delete_confirm"), role: .destructive) { if let d = deleting { app.clips.delete(d) }; deleting = nil }
            Button(t("common_cancel"), role: .cancel) { deleting = nil }
        }
    }
}

import SwiftUI

/// Everything about one video, and what can be done with it.
struct DetailsSheet: View {
    let video: Video
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @Environment(\.dismiss) private var dismiss
    @State var chooseQuality = false
    @State var expanded = false

    var body: some View {
        let s = app.settings.current
        let watch = app.progress.states[video.id]
        let download = app.downloads.items[video.id]
        let favorite = app.favorites.contains(video.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    RemoteImage(url: video.posterUrl, maxPoints: 700).aspectRatio(16 / 9, contentMode: .fit).frame(maxWidth: .infinity)
                        .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: c.surface, location: 1)], startPoint: .top, endPoint: .bottom))
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(c.scrim, in: Circle())
                    }
                    .padding(12)
                    .accessibilityLabel(t("common_close"))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(video.title).font(.pHeadlineSmall).foregroundStyle(c.textPrimary)
                    Text([formatDuration(video.duration), qualityBadge(video.maxHeight), video.publishedDate ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.pBody).foregroundStyle(c.textSecondary).padding(.top, 6)

                    if let watch, watch.canResume {
                        ProgressLine(fraction: watch.fraction).clipShape(Capsule()).padding(.top, 14)
                        Text(t("details_stopped_at", formatClock(watch.positionMs), formatTimeLeft(watch.remainingMs)))
                            .font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.top, 6)
                    } else if watch?.finished == true {
                        Text(t("common_watched")).font(.pBodySmall).foregroundStyle(c.success).padding(.top, 10)
                    }

                    Button { app.play(video, row: row) } label: {
                        Label(t(watch?.canResume == true ? "common_resume" : "common_play"), systemImage: "play.fill")
                            .font(.pTitleMedium).foregroundStyle(c.onAccent)
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(c.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 18)
                    if watch?.canResume == true {
                        Button { app.play(video, row: row, fromStart: true) } label: {
                            Label(t("details_start_over"), systemImage: "arrow.counterclockwise").font(.pLabelLarge).foregroundStyle(c.textPrimary)
                                .frame(maxWidth: .infinity).frame(height: 48)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outline, lineWidth: 1))
                        }
                        .buttonStyle(PressStyle())
                        .padding(.top, 8)
                    }

                    HStack {
                        Spacer()
                        downloadAction(download, s)
                        Spacer()
                        DetailAction(icon: favorite ? "heart.fill" : "heart", label: t(favorite ? "common_saved" : "common_favorite"), tint: favorite ? c.accent : nil) {
                            app.favorites.toggle(video)
                        }
                        if let url = video.shareUrl(s.languageCode).flatMap(URL.init(string:)) {
                            Spacer()
                            ShareLink(item: url, message: Text(video.title)) {
                                DetailActionLabel(icon: "square.and.arrow.up", label: t("common_share"), tint: nil)
                            }
                        }
                        Spacer()
                    }
                    .padding(.top, 18)

                    if download != nil { DownloadPanel(video: video).padding(.top, 16) }

                    if let watch {
                        Button {
                            app.progress.remove(video.id)
                            // "Remove from History": out of History too, every day.
                            if !watch.canResume { app.history.remove(video.id) }
                        } label: {
                            Text(t(watch.canResume ? "details_remove_continue_watching" : "details_remove_history")).font(.pLabelLarge).foregroundStyle(c.textSecondary)
                                .padding(.vertical, 10)
                        }
                        .padding(.top, 8)
                    }

                    if let description = video.description, !description.isEmpty {
                        Text(description).font(.pBody).foregroundStyle(c.textSecondary).lineLimit(expanded ? nil : 4)
                            .padding(.top, 12)
                            .onTapGesture { withAnimation { expanded.toggle() } }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 28)
            }
        }
        .background(c.surface.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(c.surface)
        .sheet(isPresented: $chooseQuality) {
            QualitySheet(video: video, title: t("details_download_quality"), selected: nil, downloaded: nil, showAuto: false) { q in
                if let q { app.downloads.downloadAsHeard(video, quality: q, language: s.languageCode) }
                chooseQuality = false
            }
            .environment(\.pocket, c)
        }
    }

    @ViewBuilder private func downloadAction(_ download: DownloadItem?, _ s: Settings) -> some View {
        switch download?.status {
        case nil:
            DetailAction(icon: "arrow.down.to.line", label: t("common_download"), tint: nil) {
                if let q = video.audioQuality { app.downloads.downloadAsHeard(video, quality: q, language: s.languageCode) }
                else if let q = s.downloadQuality, video.qualities.contains(q) { app.downloads.downloadAsHeard(video, quality: q, language: s.languageCode) }
                else { chooseQuality = true }
            }
        case .done?:
            DetailAction(icon: "checkmark.circle.fill", label: t("common_downloaded"), tint: c.success) {}
        case .failed?:
            DetailAction(icon: "arrow.clockwise", label: t("common_retry"), tint: nil) { app.downloads.retry(video.id) }
        case .paused?:
            DetailAction(icon: "arrow.down.to.line", label: t("common_resume"), tint: nil) { app.downloads.resume(video.id) }
        default:
            DetailAction(icon: "pause.fill", label: t("common_pause"), tint: nil) { app.downloads.pause(video.id) }
        }
    }
}

private struct DetailAction: View {
    let icon: String
    let label: String
    let tint: Color?
    let action: () -> Void
    var body: some View {
        Button(action: action) { DetailActionLabel(icon: icon, label: label, tint: tint) }.buttonStyle(PressStyle())
    }
}

private struct DetailActionLabel: View {
    let icon: String
    let label: String
    let tint: Color?
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22)).foregroundStyle(tint ?? c.textPrimary).frame(height: 26)
            Text(label).font(.pLabelMedium).foregroundStyle(c.textSecondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

/// Progress or size of the download, with delete.
private struct DownloadPanel: View {
    let video: Video
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        if let item = app.downloads.items[video.id] {
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if item.status == .failed { Image(systemName: "exclamationmark.circle").foregroundStyle(c.error) }
                        Text(label(item)).font(.pBodySmall).foregroundStyle(c.textPrimary)
                    }
                    if item.status != .done { ProgressView(value: item.progress).tint(c.accent) }
                }
                Spacer()
                Button { app.downloads.remove(video.id) } label: {
                    Image(systemName: "trash").foregroundStyle(c.textSecondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel(t(item.isDone ? "common_delete_download" : "common_cancel_download"))
            }
            .padding(.leading, 16).padding(.vertical, 6)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func label(_ item: DownloadItem) -> String {
        switch item.status {
        case .done: return t("details_download_done", item.quality, formatBytes(item.bytes))
        case .downloading: return t("details_download_progress", item.quality, Int(item.progress * 100), formatBytes(item.totalBytes))
        case .queued: return t("details_download_queued", item.quality)
        case .waiting: return t("details_download_waiting_wifi", item.quality)
        case .paused: return t("details_download_paused", Int(item.progress * 100))
        case .failed: return t("details_download_failed")
        }
    }
}

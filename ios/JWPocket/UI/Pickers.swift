import SwiftUI

/// Subtitles for this video only: off, the language heard, or any other it's published in.
struct SubtitleSheet: View {
    let ownLanguageName: String?
    let others: [Language]
    let pinned: [String]
    let selected: String?
    let showingLanguage: String?
    let onPick: (String?) -> Void
    @State var query = ""
    @Environment(\.pocket) private var c

    var body: some View {
        let q = normalizeText(query)
        let shown = q.isEmpty ? others : others.filter { normalizeText($0.vernacular).contains(q) || normalizeText($0.name).contains(q) }
        ChoiceSheet(title: t("player_subtitles"), note: t("player_subtitles_hint")) {
            ChoiceRow(label: t("player_subtitles_off_choice"), selected: selected == Settings.subtitlesOff) { onPick(Settings.subtitlesOff) }
            if let ownLanguageName {
                ChoiceRow(label: t("player_subtitles_same_as_video"), selected: selected == nil && showingLanguage != nil, detail: ownLanguageName) { onPick(nil) }
            } else if others.isEmpty {
                Text(t("player_subtitles_none")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 24).padding(.vertical, 8)
            }
            if others.count > 8 { LanguageSearchField(query: $query) }
            if !others.isEmpty && shown.isEmpty {
                Text(t("player_subtitles_no_match", query)).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 24).padding(.vertical, 8)
            }
            if ownLanguageName != nil && others.isEmpty {
                Text(t("player_subtitles_no_others")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 24).padding(.vertical, 8)
            }
            ForEach(shown) { lang in
                ChoiceRow(label: lang.vernacular, selected: selected == lang.code,
                          detail: pinned.contains(lang.code) ? t("player_subtitles_most_used", lang.name) : (lang.name != lang.vernacular ? lang.name : nil)) { onPick(lang.code) }
            }
        }
    }
}

/// The language heard, for this video only, from where you are now.
struct LanguageSheet: View {
    let libraryLanguageName: String
    let others: [Language]
    let pinned: [String]
    let selected: String?
    let onPick: (String?) -> Void
    @State var query = ""
    @Environment(\.pocket) private var c

    var body: some View {
        let q = normalizeText(query)
        let shown = q.isEmpty ? others : others.filter { normalizeText($0.vernacular).contains(q) || normalizeText($0.name).contains(q) }
        ChoiceSheet(title: t("player_language_title"), note: t("player_language_hint", libraryLanguageName)) {
            ChoiceRow(label: libraryLanguageName, selected: selected == nil, detail: t("player_language_library")) { onPick(nil) }
            if others.count > 8 { LanguageSearchField(query: $query) }
            ForEach(shown) { lang in
                ChoiceRow(label: lang.vernacular, selected: selected == lang.code,
                          detail: pinned.contains(lang.code) ? t("player_subtitles_most_used", lang.name) : (lang.name != lang.vernacular ? lang.name : nil)) { onPick(lang.code) }
            }
        }
    }
}

private struct LanguageSearchField: View {
    @Binding var query: String
    @Environment(\.pocket) private var c
    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(c.textSecondary)
            TextField(t("player_search_languages"), text: $query).foregroundStyle(c.textPrimary).autocorrectionDisabled()
        }
        .padding(12)
        .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16).padding(.vertical, 6)
    }
}

struct QualitySheet: View {
    let video: Video
    let title: String
    let selected: String?
    let downloaded: String?
    let showAuto: Bool
    let onPick: (String?) -> Void

    var body: some View {
        ChoiceSheet(title: title) {
            if showAuto {
                ChoiceRow(label: t("player_quality_auto"), selected: selected == nil || downloaded != nil, detail: downloaded.map { t("player_pill_downloaded", $0) } ?? t("player_quality_auto_detail")) { onPick(nil) }
            }
            ForEach(video.qualities.reversed(), id: \.self) { q in
                ChoiceRow(label: q, selected: showAuto && downloaded == nil && selected == q,
                          detail: video.file(q)?.filesize.map(formatBytes)) { onPick(q) }
            }
        }
    }
}

struct SpeedSheet: View {
    let selected: Float
    let onPick: (Float) -> Void
    var body: some View {
        ChoiceSheet(title: t("player_speed_title")) {
            ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 1.75, 2], id: \.self) { s in
                ChoiceRow(label: s == 1 ? t("player_speed_normal") : "\(s.formatted())×", selected: selected == s) { onPick(s) }
            }
        }
    }
}

struct SleepSheet: View {
    let active: Bool
    let onPick: (Int?) -> Void
    var body: some View {
        ChoiceSheet(title: t("player_sleep_timer"), note: t("player_sleep_hint")) {
            if active { ChoiceRow(label: t("player_sleep_turn_off"), selected: false) { onPick(nil) } }
            ChoiceRow(label: t("player_sleep_end_of_video"), selected: false) { onPick(0) }
            ForEach([5, 15, 30, 45, 60, 90], id: \.self) { m in ChoiceRow(label: tp("player_sleep_minutes", m), selected: false) { onPick(m) } }
        }
    }
}

/// The tip that comes after the same language (or subtitles) was picked video after video.
struct LanguageTipCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    var body: some View {
        if let tip = app.tips.tip {
            let name = app.languages.name(tip.language)
            let off = tip.language == Settings.subtitlesOff
            let title = tip.kind == .videoLanguage ? t("tip_video_title", name) : off ? t("tip_subtitles_off_title") : t("tip_subtitles_title", name)
            let message = tip.kind == .videoLanguage ? t("tip_video_body", name) : off ? t("tip_subtitles_off_body") : t("tip_subtitles_body", name)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "lightbulb.fill").foregroundStyle(c.accent)
                    Text(title).font(.pTitleSmall).foregroundStyle(c.textPrimary)
                    Spacer()
                    Button { app.tips.dismiss(tip) } label: { Image(systemName: "xmark").foregroundStyle(c.textSecondary).frame(width: 36, height: 36) }
                        .accessibilityLabel(t("tip_not_now"))
                }
                Text(message).font(.pBodySmall).foregroundStyle(c.textSecondary)
                HStack {
                    Spacer()
                    Button(t("tip_not_now")) { app.tips.dismiss(tip) }.foregroundStyle(c.textSecondary)
                    Button(t("tip_make_default")) { app.acceptTip(tip) }.foregroundStyle(c.accent).padding(.leading, 12)
                }
                .font(.pLabelLarge)
                .padding(.vertical, 6)
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.top, 6)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

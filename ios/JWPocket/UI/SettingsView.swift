import SwiftUI
import UserNotifications

private let qualities = ["240p", "360p", "480p", "720p", "1080p"]

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State var pick: String? = nil
    @State var notificationsAllowed = false
    @State var cascade: (tag: String?, language: Language)? = nil

    var body: some View {
        let s = app.settings.current
        let repo = app.settings
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                group(t("settings_group_language"))
                Text(t("settings_language_note")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 20).padding(.bottom, 4)
                entry(t("settings_app_language"), s.appLanguage.map(AppLanguage.name) ?? t("settings_device_language", AppLanguage.name(AppLanguage.effective(nil))),
                      inherited: s.appLanguage == nil) { pick = "app" }
                entry(t("settings_video_language"), s.languageName) { push(.videoLanguage) }
                entry(t("settings_subtitle_language"), subtitleLabel(s), inherited: s.subtitleLanguage == nil) { push(.subtitleLanguage) }
                entry(t("bible_language_title"), s.bibleLanguage.map(app.languages.name) ?? s.languageName, inherited: s.bibleLanguage == nil) { push(.bibleLanguage) }

                group(t("settings_group_appearance"))
                entry(t("theme_title"), PocketPalette.of(s.theme).label) { pick = "theme" }

                group(t("settings_group_playback"))
                toggle(t("settings_background_title"), t("settings_background_detail"), s.backgroundPlayback) { v in repo.update { $0.backgroundPlayback = v } }
                toggle(t("settings_pip_title"), t("settings_pip_detail"), s.autoPictureInPicture) { v in repo.update { $0.autoPictureInPicture = v } }
                toggle(t("settings_autoplay_title"), t("settings_autoplay_detail"), s.autoplayNext) { v in repo.update { $0.autoplayNext = v } }
                entry(t("settings_streaming_quality"), s.streamQuality ?? t("quality_auto")) { pick = "stream" }
                entry(t("listen_saver_title"), listenLabel(s.listenSaver)) { pick = "listen" }

                group(t("settings_group_subtitles"))
                VStack(alignment: .leading) {
                    Text(t("settings_subtitle_size")).font(.pBodyLarge).foregroundStyle(c.textPrimary)
                    Slider(value: Binding(get: { s.subtitleScale }, set: { v in repo.update { $0.subtitleScale = v } }), in: 0.75...1.75, step: 0.25)
                    Text("Aa").font(.system(size: 17 * s.subtitleScale, weight: .medium)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20).padding(.vertical, 8)

                group(t("settings_group_downloads"))
                entry(t("settings_download_quality"), s.downloadQuality ?? t("quality_ask_every_time")) { pick = "download" }
                toggle(t("settings_wifi_only_title"), t("settings_wifi_only_detail"), s.wifiOnlyDownloads) { v in repo.update { $0.wifiOnlyDownloads = v } }
                entry(t("settings_manage_downloads_title"), t("settings_manage_downloads_detail")) { app.ui.open(.library) }

                group(t("settings_group_notifications"))
                toggle(t("settings_notify_broadcasting_title"), t("settings_notify_broadcasting_detail"), s.notifyBroadcasting && notificationsAllowed) { v in
                    setNotify(v) { $0.notifyBroadcasting = v }
                }
                toggle(t("settings_notify_news_title"), t("settings_notify_news_detail"), s.notifyNews && notificationsAllowed) { v in
                    setNotify(v) { $0.notifyNews = v }
                }

                group(t("settings_group_app"))
                entry(t("settings_version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"),
                      tx("settings_updates_app_store", "Updates come through the App Store")) {}
                Text(t("settings_disclaimer")).font(.pBodySmall).foregroundStyle(c.textMuted).padding(20)
            }
        }
        .navigationTitle(t("nav_settings"))
        .pocketPage()
        .task { await refreshPermission() }
        .onChange(of: phase) { _, p in if p == .active { Task { await refreshPermission() } } }
        .sheet(item: Binding(get: { pick.map(SheetId.init) }, set: { pick = $0?.id })) { sheet in sheetContent(sheet.id) }
        .alert(cascade.map { t("cascade_app_title", $0.language.vernacular) } ?? "", isPresented: Binding(get: { cascade != nil }, set: { if !$0 { cascade = nil } })) {
            if let cascade {
                Button(t("cascade_app_yes")) { applyAppLanguage(cascade.tag, videos: cascade.language, subtitlesToo: true) }
                Button(t("cascade_app_videos_only")) { applyAppLanguage(cascade.tag, videos: cascade.language, subtitlesToo: false) }
                Button(t("cascade_app_no"), role: .cancel) { applyAppLanguage(cascade.tag, videos: nil, subtitlesToo: false) }
            }
        } message: {
            Text(cascade.map { t("cascade_app_text", $0.language.vernacular) } ?? "")
        }
    }

    private struct SheetId: Identifiable { let id: String }

    @ViewBuilder private func sheetContent(_ id: String) -> some View {
        let s = app.settings.current
        let repo = app.settings
        Group {
            switch id {
            case "app":
                ChoiceSheet(title: t("settings_app_language")) {
                    ChoiceRow(label: t("settings_device_language", AppLanguage.name(AppLanguage.effective(nil))), selected: s.appLanguage == nil) { pickAppLanguage(nil) }
                    ForEach(AppLanguage.supported, id: \.tag) { lang in ChoiceRow(label: lang.name, selected: s.appLanguage == lang.tag) { pickAppLanguage(lang.tag) } }
                }
            case "stream":
                ChoiceSheet(title: t("settings_streaming_quality"), note: t("quality_streaming_note")) {
                    ChoiceRow(label: t("quality_auto"), selected: s.streamQuality == nil, detail: t("quality_auto_detail")) { repo.update { $0.streamQuality = nil }; pick = nil }
                    ForEach(qualities, id: \.self) { q in ChoiceRow(label: q, selected: s.streamQuality == q) { repo.update { $0.streamQuality = q }; pick = nil } }
                }
            case "download":
                ChoiceSheet(title: t("settings_download_quality"), note: t("quality_download_note")) {
                    ChoiceRow(label: t("quality_ask_every_time"), selected: s.downloadQuality == nil) { repo.update { $0.downloadQuality = nil }; pick = nil }
                    ForEach(qualities, id: \.self) { q in ChoiceRow(label: q, selected: s.downloadQuality == q) { repo.update { $0.downloadQuality = q }; pick = nil } }
                }
            case "listen":
                ChoiceSheet(title: t("listen_saver_title"), note: t("listen_saver_note")) {
                    ForEach([ListenSaver.mobileData, .always, .off], id: \.self) { option in
                        ChoiceRow(label: listenLabel(option), selected: s.listenSaver == option) { repo.update { $0.listenSaver = option }; pick = nil }
                    }
                }
            default:
                ChoiceSheet(title: t("theme_title")) {
                    ForEach(PocketPalette.allCases) { p in
                        ChoiceRow(label: p.label, selected: PocketPalette.of(s.theme) == p, detail: t(p.light ? "theme_kind_light" : "theme_kind_dark"),
                                  action: { repo.update { $0.theme = p.rawValue }; pick = nil }) { ThemeSwatch(palette: p) }
                    }
                }
            }
        }
        .environment(\.pocket, app.palette)
    }

    private func push(_ route: Route) { app.ui.paths[app.ui.tab, default: []].append(route) }

    /// App language: if the library has videos in it, asks whether videos (and subtitles) follow.
    private func pickAppLanguage(_ tag: String?) {
        pick = nil
        if let match = app.languages.forLocale(AppLanguage.effective(tag)), match.code != app.settings.current.languageCode {
            cascade = (tag, match)
        } else {
            applyAppLanguage(tag, videos: nil, subtitlesToo: false)
        }
    }

    private func applyAppLanguage(_ tag: String?, videos: Language?, subtitlesToo: Bool) {
        app.settings.setAppLanguage(tag)
        if let videos {
            app.changeLibraryLanguage(videos.code, videos.vernacular)
            if subtitlesToo { app.settings.setSubtitleLanguage(nil) }
        }
        cascade = nil
    }

    /// Turning one on keeps the choice and asks for permission (or opens the app's notification
    /// settings when notifications were turned off there). Refused: it simply stays off.
    private func setNotify(_ on: Bool, _ change: @escaping (inout Settings) -> Void) {
        app.settings.update(change)
        guard on, !notificationsAllowed else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            } else if status == .denied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            }
            await refreshPermission()
        }
    }

    private func refreshPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsAllowed = status == .authorized || status == .provisional || status == .ephemeral
    }

    private func subtitleLabel(_ s: Settings) -> String {
        switch s.subtitleLanguage {
        case nil: return s.languageName
        case Settings.subtitlesOff?: return t("subtitles_off")
        case let code?: return app.languages.name(code)
        }
    }

    private func listenLabel(_ saver: ListenSaver) -> String {
        switch saver {
        case .mobileData: return t("listen_saver_mobile")
        case .always: return t("listen_saver_always")
        case .off: return t("listen_saver_off")
        }
    }

    private func group(_ title: String) -> some View {
        Text(title.uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(c.accent).padding(.leading, 20).padding(.top, 24).padding(.bottom, 4)
    }

    /// [inherited]: the value follows another setting, shown dimmed until something else is picked.
    private func entry(_ title: String, _ value: String, inherited: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pBodyLarge).foregroundStyle(c.textPrimary)
                Text(value).font(.pBodySmall).foregroundStyle(inherited ? c.textMuted : c.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ title: String, _ detail: String, _ on: Bool, _ change: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: change)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pBodyLarge).foregroundStyle(c.textPrimary)
                Text(detail).font(.pBodySmall).foregroundStyle(c.textSecondary)
            }
        }
        .tint(c.accent)
        .padding(.horizontal, 20).padding(.vertical, 10)
    }
}

/// A searchable list of languages.
struct LanguageList<Header: View>: View {
    let languages: [Language]
    let selected: String?
    var pinned: [String] = []
    let onPick: (Language) -> Void
    @ViewBuilder var header: () -> Header
    @State var query = ""
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let q = normalizeText(query)
        let shown = q.isEmpty ? languages : languages.filter { normalizeText($0.vernacular).contains(q) || normalizeText($0.name).contains(q) }
        List {
            if q.isEmpty { header() }
            ForEach(shown) { lang in
                Button { onPick(lang) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.vernacular).font(.pBodyLarge).foregroundStyle(lang.code == selected ? c.accent : c.textPrimary)
                            let mostUsed = pinned.contains(lang.code) && app.settings.current.mostUsedLanguages.contains(lang.code)
                            if mostUsed { Text(t("player_subtitles_most_used", lang.name)).font(.pBodySmall).foregroundStyle(c.textSecondary) }
                            else if lang.name != lang.vernacular { Text(lang.name).font(.pBodySmall).foregroundStyle(c.textSecondary) }
                        }
                        Spacer()
                        if lang.code == selected { Image(systemName: "checkmark").foregroundStyle(c.accent) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(c.background)
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: t("search_languages"))
    }
}

extension LanguageList where Header == EmptyView {
    init(languages: [Language], selected: String?, pinned: [String] = [], onPick: @escaping (Language) -> Void) {
        self.init(languages: languages, selected: selected, pinned: pinned, onPick: onPick) { EmptyView() }
    }
}

/// Default video (and audio) language.
struct VideoLanguageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        LanguageList(languages: app.languages.languages, selected: app.settings.current.languageCode, onPick: { lang in
            app.changeLibraryLanguage(lang.code, lang.vernacular)
            dismiss()
        })
        .navigationTitle(t("nav_library_language"))
    }
}

/// Bible language: the video language unless another is picked.
struct BibleLanguageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pocket) private var c
    var body: some View {
        let s = app.settings.current
        LanguageList(languages: app.languages.languages.filter { !$0.isSignLanguage }, selected: s.bibleLanguage, onPick: { lang in
            app.settings.setBibleLanguage(lang.code); dismiss()
        }) {
            ChoiceRow(label: t("language_follow_videos", s.languageName), selected: s.bibleLanguage == nil) { app.settings.setBibleLanguage(nil); dismiss() }
                .listRowInsets(EdgeInsets()).listRowBackground(c.background)
        }
        .navigationTitle(t("bible_language_title"))
    }
}

struct SubtitleLanguageView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pocket) private var c
    var body: some View {
        let s = app.settings.current
        let list = SubtitleRepository.subtitleLanguages(app.languages.languages, pinned: s.pinnedLanguages)
        LanguageList(languages: list, selected: s.subtitleLanguage, pinned: s.pinnedLanguages, onPick: { lang in
            app.settings.setSubtitleLanguage(lang.code); dismiss()
        }) {
            Group {
                ChoiceRow(label: t("language_follow_videos", s.languageName), selected: s.subtitleLanguage == nil) { app.settings.setSubtitleLanguage(nil); dismiss() }
                ChoiceRow(label: t("subtitles_off"), selected: s.subtitleLanguage == Settings.subtitlesOff) { app.settings.setSubtitleLanguage(Settings.subtitlesOff); dismiss() }
                Text(t("subtitles_any_language_note")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 20).padding(.vertical, 8)
            }
            .listRowInsets(EdgeInsets()).listRowBackground(c.background)
        }
        .navigationTitle(t("nav_subtitle_language"))
    }
}

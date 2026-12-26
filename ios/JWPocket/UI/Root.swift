import SwiftUI

/// Pages pushed inside a tab (the Android app's navigation routes).
enum Route: Hashable {
    case category(String)
    case section(String, String)
    case album(String)
    case bibleBook(Int)
    case settings
    case videoLanguage
    case subtitleLanguage
    case downloads(DownloadKind)
    case favorites
    /// Everything played; [bibleOnly]: from the Bible tab's ⋮, Bible chapters only.
    case history(bibleOnly: Bool)
}

extension Route {
    var isHistory: Bool { if case .history = self { return true } else { return false } }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State var visited: Set<Tab> = [.home]

    var body: some View {
        @Bindable var ui = app.ui
        let palette = app.palette
        ZStack {
            ZStack {
                ForEach(Tab.allCases, id: \.self) { tab in
                    if visited.contains(tab) {
                        TabRoot(tab: tab)
                            .opacity(tab == ui.tab ? 1 : 0)
                            .allowsHitTesting(tab == ui.tab)
                            .accessibilityHidden(tab != ui.tab)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let snack = ui.snack { SnackBar(snack: snack).id(snack.id).transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            .animation(.easeOut(duration: 0.2), value: ui.snack?.id)
            .safeAreaInset(edge: .bottom, spacing: 0) { BottomBar() }
            .background(palette.background.ignoresSafeArea())

            // Looking back at a past run or a year: its colour round the whole screen, on the Bible screens.
            if ui.tab == .bible, !(ui.expanded && app.player.active), let color = pastColor(app.runs.state, ui.runs.view, palette),
               ui.paths[.bible]?.last?.isHistory != true {
                PastFrame(color: color).zIndex(1)
            }

            if ui.expanded && app.player.active {
                FullPlayerView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
            // A feature new since the last version: one card, once (after the launch animation and the theme question).
            if ui.splashDone && app.settings.current.theme != nil {
                WhatsNewOverlay().zIndex(2.5)
            }
            // Its "Show me": the guided tour of reading cycles.
            RunsTourOverlay().zIndex(2.6)
            if ui.splashDone && app.settings.current.theme == nil {
                ThemePickerView().zIndex(3).transition(.opacity)
            }
            if !ui.splashDone {
                SplashView { withAnimation(.easeOut(duration: 0.25)) { ui.splashDone = true } }.zIndex(4)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: ui.expanded && app.player.active)
        .environment(\.pocket, palette)
        .preferredColorScheme(palette.light ? .light : .dark)
        .tint(palette.accent)
        .sheet(item: $ui.details) { request in
            DetailsSheet(video: request.video, row: request.row)
                .environment(\.pocket, palette)
                .preferredColorScheme(palette.light ? .light : .dark)
        }
        .onChange(of: ui.tab) { _, tab in visited.insert(tab) }
        .task {
            #if DEBUG
            await screenshotSetup()
            #endif
        }
        .onChange(of: app.player.active) { _, active in if !active { ui.expanded = false } }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active:
                app.player.setInBackground(false)
                NewVideoCheck.checkIfDue(app: app)
            case .background:
                app.player.setInBackground(true)
                // History's waiting positions, with a little time to write them before iOS suspends the app.
                let task = UIApplication.shared.beginBackgroundTask(expirationHandler: nil)
                app.history.flush()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { UIApplication.shared.endBackgroundTask(task) }
                NewVideoCheck.schedule(app.settings.current)
            default: break
            }
        }
        .onChange(of: app.settings.current.notifyNews) { _, _ in NewVideoCheck.sync(app.settings.current) }
        .onChange(of: app.settings.current.notifyBroadcasting) { _, _ in NewVideoCheck.sync(app.settings.current) }
        .onChange(of: app.settings.current.autoPictureInPicture) { _, _ in app.player.updateAutoPip() }
        .onChange(of: app.settings.current.wifiOnlyDownloads) { _, _ in app.downloads.requirementsChanged() }
        .onChange(of: app.network.onWifi) { _, _ in if app.settings.current.wifiOnlyDownloads { app.downloads.requirementsChanged() } }
    }

    #if DEBUG
    /// Debug builds only, for the cloud build's screenshots. Launch arguments:
    /// `-shotTheme charcoal` skips the theme picker; `-shotTab bible` opens a tab;
    /// `-shotRoute settings | category:VODChildren | bibleBook:19` opens a page on it;
    /// `-shotPlay mini | full` plays the newest video (mini player or full player);
    /// `-shotDetails YES` opens the second-newest video's details sheet.
    /// Runs: `-shotRuns demo` fills two runs (and History); `-shotRunsView past | year` looks back at the
    /// earlier run or this year; `-shotRunsWindow picker | newRun` opens a Runs window; `-shotEditRun past`
    /// opens the earlier run's pencil, `-shotDeleteRun ask` asks to delete it and `-shotDeleteRun confirm` confirms
    /// (the windows close, the Undo message stays); `-shotStartRun YES` starts a new run (Undo message); `-shotWhatsNew YES` shows the What's new card; `-shotRoute history | bibleHistory`.
    /// `-shotTour menu | entry | sheet` shows a step of the reading cycles tour; `-shotBible V` sets the Bible language (JW code).
    private func screenshotSetup() async {
        let d = UserDefaults.standard
        if let theme = d.string(forKey: "shotTheme") {
            // Settings saved by earlier shots keep the card away; screenshots show it only when asked.
            let seen: Set<String> = d.bool(forKey: "shotWhatsNew") ? [] : Set(WhatsNew.all.map(\.key))
            let bible = d.string(forKey: "shotBible")
            app.settings.update { $0.theme = theme; $0.bibleLanguage = bible }
            app.settings.setFeaturesSeen(seen)
        }
        if d.string(forKey: "shotRuns") == "demo" {
            app.runs.loadDemo()
            let language = app.settings.current.bibleLanguageCode
            Task { if app.history.entries.isEmpty, let books = await app.bible.load(language) { app.history.loadDemo(books.flatMap(\.chapters)) } }
        }
        let runs = app.runs.state
        switch d.string(forKey: "shotRunsView") {
        case "past": if let past = runs.past.first { app.ui.runs.view = .run(past.id) }
        case "year": app.ui.runs.view = .year(RunsState.yearOf(nowMs()))
        default: break
        }
        if let tab = d.string(forKey: "shotTab").flatMap(Tab.init(rawValue:)) {
            let parts = (d.string(forKey: "shotRoute") ?? "").split(separator: ":", maxSplits: 1).map(String.init)
            var route: Route?
            switch parts.first ?? "" {
            case "settings": route = .settings
            case "category" where parts.count == 2: route = .category(parts[1])
            case "bibleBook" where parts.count == 2: route = Int(parts[1]).map { Route.bibleBook($0) }
            case "history": route = .history(bibleOnly: false)
            case "bibleHistory": route = .history(bibleOnly: true)
            default: route = nil
            }
            app.ui.open(tab, route)
        }
        if let window = d.string(forKey: "shotRunsWindow").flatMap(RunsWindow.init(rawValue:)) {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            app.ui.runs.window = window
            if d.string(forKey: "shotEditRun") == "past", let past = runs.past.first {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                app.ui.runs.editing = past.id
                if d.string(forKey: "shotDeleteRun") == "ask" || d.string(forKey: "shotDeleteRun") == "confirm" {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    app.ui.runs.confirmingDelete = true
                }
            }
        }
        if let step = d.string(forKey: "shotTour") {
            // As the card's Show me starts it; each step after the one before, as taps would.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            app.ui.tour = .menu
            if step != "menu" {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                app.ui.tour = .entry
            }
            if step == "sheet" {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                app.ui.runs.window = .picker
                app.ui.tour = .sheet
            }
        }
        if d.bool(forKey: "shotStartRun") {
            // What the New run window's Start does (the Undo message stays).
            app.startRun(runs.defaultName(RunsState.yearOf(nowMs()) + 1), color: runs.nextColor())
        }
        if d.string(forKey: "shotDeleteRun") == "confirm", let past = runs.past.first {
            // What the alert's Delete does, with the Runs sheet and the edit window open.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            app.confirmDeleteRun(past)
        }
        let play = d.string(forKey: "shotPlay")
        let details = d.bool(forKey: "shotDetails")
        guard play != nil || details else { return }
        for await state in app.library.latest(app.settings.current.languageCode) {
            guard let videos = state.data, let first = videos.first else { continue }
            if let play {
                // From the start: a resumed video stays black in the simulator's screenshots.
                app.player.play(first, row: videos, fromStart: true)
                app.ui.expanded = play == "full"
            }
            if details { app.ui.details = DetailsRequest(video: videos.count > 1 ? videos[1] : first, row: videos) }
            break
        }
    }
    #endif
}

/// One tab with its own page stack; tapping the tab you're on goes back to its first page.
struct TabRoot: View {
    let tab: Tab
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let path = Binding<[Route]>(get: { app.ui.paths[tab] ?? [] }, set: { app.ui.paths[tab] = $0 })
        NavigationStack(path: path) {
            root
                .navigationDestination(for: Route.self) { destination($0) }
        }
        // The Runs sheet and the New run window, over every Bible screen.
        .sheet(item: Binding(get: { tab == .bible ? app.ui.runs.window : nil }, set: { app.ui.runs.window = $0 })) { window in
            Group {
                switch window {
                case .picker: RunsSheet().presentationDetents([.medium, .large]).presentationDragIndicator(.visible).presentationBackground(c.surface)
                case .newRun: NewRunSheet()
                }
            }
            .pocketSheet(c)
        }
    }

    @ViewBuilder private var root: some View {
        switch tab {
        case .home: HomeView()
        case .browse: BrowseView()
        case .bible: BibleView()
        case .search: SearchView()
        case .library: LibraryView()
        }
    }

    @ViewBuilder private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case .category(let key): CategoryView(key: key)
            case .section(let cat, let sec): SectionView(categoryKey: cat, sectionKey: sec)
            case .album(let sec): AlbumView(sectionKey: sec)
            case .bibleBook(let n): BibleBookView(bookNumber: n)
            case .settings: SettingsView()
            case .videoLanguage: VideoLanguageView()
            case .subtitleLanguage: SubtitleLanguageView()
            case .downloads(let kind): LibraryDownloadsView(kind: kind)
            case .favorites: LibraryFavoritesView()
            case .history(let bibleOnly): HistoryView(bibleOnly: bibleOnly)
            }
        }
        .pocketPage()
    }
}

extension View {
    /// The page background and a navigation bar in the theme's colours.
    func pocketPage() -> some View { modifier(PocketPage()) }
}

private struct PocketPage: ViewModifier {
    @Environment(\.pocket) private var c
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(c.background.ignoresSafeArea())
            .toolbarBackground(c.background, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// A short message at the bottom with an optional action (Undo); it goes after a few seconds.
private struct SnackBar: View {
    let snack: Snack
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        HStack(spacing: 12) {
            Text(snack.message).font(.pBody).foregroundStyle(c.light ? .white : Color(hex: 0x1B1E25)).frame(maxWidth: .infinity, alignment: .leading)
            if let action = snack.action {
                Button {
                    app.ui.snack = nil
                    snack.onAction?()
                } label: {
                    // The action in a colour that reads on the bar: light in light themes (dark bar), dark in dark ones.
                    Text(action).font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.light ? c.accentOnImage : c.accent.blend(0, 0.3))
                        .padding(.horizontal, 8).frame(minHeight: 44)
                }
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 4).frame(minHeight: 48)
        .background(Color(hex: c.light ? 0x2B2F37 : 0xE6E8EC), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .padding(.horizontal, 12).padding(.bottom, 8)
        .task(id: snack.id) {
            // After the windows closing under it have moved VoiceOver's focus.
            try? await Task.sleep(nanoseconds: 500_000_000)
            UIAccessibility.post(notification: .announcement, argument: [snack.message, snack.action].compactMap { $0 }.joined(separator: ". "))
            guard !snack.sticky else { return }
            // VoiceOver users get a minute to reach Undo.
            let seconds: UInt64 = snack.action != nil && UIAccessibility.isVoiceOverRunning ? 60 : snack.long ? 10 : snack.action == nil ? 4 : 6
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000 - 500_000_000)
            if app.ui.snack?.id == snack.id { app.ui.snack = nil }
        }
    }
}

/// The mini player (when something plays and the full player is closed) above the tab bar.
struct BottomBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        VStack(spacing: 0) {
            if app.player.active && !app.ui.expanded {
                MiniPlayerView().transition(.move(edge: .bottom).combined(with: .opacity))
            }
            PocketTabBar()
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: app.player.active)
    }
}

/// The bottom tab bar. The tab you're on is in the theme's active tab colour, its icon filled and a little
/// bigger; a tap makes it bounce with a drop of colour splashing out (the Android "jelly").
struct PocketTabBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let activeDownloads = app.downloads.items.values.filter(\.isActive).count
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                TabButton(tab: tab, selected: app.ui.tab == tab, badge: tab == .library ? activeDownloads : 0) {
                    if app.ui.tab == tab { app.ui.paths[tab] = [] } else { app.ui.tab = tab }
                }
            }
        }
        .frame(height: 60)
        .padding(.top, 4)
        .background(c.surface.ignoresSafeArea(edges: .bottom))
    }
}

private struct TabButton: View {
    let tab: Tab
    let selected: Bool
    let badge: Int
    let action: () -> Void
    @State var taps = 0
    @State var drop = false
    @State var dropAngle = 0.0
    @Environment(\.pocket) private var c

    var body: some View {
        Button {
            taps += 1
            dropAngle = Double.random(in: 0..<(2 * .pi))
            drop = false
            withAnimation(.easeOut(duration: 0.55)) { drop = true }
            action()
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle().fill(c.accent.opacity(0.45))
                        .frame(width: drop ? 4 : 12, height: drop ? 4 : 12)
                        .offset(x: drop ? cos(dropAngle) * 18 : 0, y: drop ? sin(dropAngle) * 12 : 0)
                        .opacity(drop ? 0 : (taps > 0 ? 1 : 0))
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: selected ? .semibold : .regular))
                        .symbolEffect(.bounce, value: taps)
                        .scaleEffect(selected ? 1.18 : 1)
                        .foregroundStyle(selected ? c.tabActive : c.tabIdle)
                        .overlay(alignment: .topTrailing) {
                            if badge > 0 {
                                Text("\(badge)").font(.system(size: 10, weight: .bold)).foregroundStyle(c.onAccent)
                                    .padding(.horizontal, 5).frame(minWidth: 16, minHeight: 16)
                                    .background(c.accent, in: Capsule()).offset(x: 10, y: -6)
                            }
                        }
                }
                .frame(width: 60, height: 30)
                Text(tab.label).font(.system(size: 11, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? c.tabActive : c.tabIdle).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selected)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: taps)
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var symbol: String {
        guard selected else { return tab.icon }
        return tab == .search ? tab.icon : tab.icon + ".fill"
    }
}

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
    case bibleLanguage
    case downloads(DownloadKind)
    case favorites
    case clips
    case history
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
            .safeAreaInset(edge: .bottom, spacing: 0) { BottomBar() }
            .background(palette.background.ignoresSafeArea())

            if ui.expanded && app.player.active {
                FullPlayerView()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(2)
            }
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
    private func screenshotSetup() async {
        let d = UserDefaults.standard
        if let theme = d.string(forKey: "shotTheme") { app.settings.update { $0.theme = theme } }
        if let tab = d.string(forKey: "shotTab").flatMap(Tab.init(rawValue:)) {
            let parts = (d.string(forKey: "shotRoute") ?? "").split(separator: ":", maxSplits: 1).map(String.init)
            var route: Route?
            switch parts.first ?? "" {
            case "settings": route = .settings
            case "category" where parts.count == 2: route = .category(parts[1])
            case "bibleBook" where parts.count == 2: route = Int(parts[1]).map { Route.bibleBook($0) }
            default: route = nil
            }
            app.ui.open(tab, route)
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
            case .bibleLanguage: BibleLanguageView()
            case .downloads(let kind): LibraryDownloadsView(kind: kind)
            case .favorites: LibraryFavoritesView()
            case .clips: LibraryClipsView()
            case .history: LibraryHistoryView()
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

/// The bottom tab bar. The tab you're on is in the accent colour, its icon filled and a little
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
                        .foregroundStyle(selected ? c.accent : c.textMuted)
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
                    .foregroundStyle(selected ? c.accent : c.textMuted).lineLimit(1).minimumScaleFactor(0.8)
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

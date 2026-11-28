import SwiftUI

/// Home: the newest video as a hero, Continue watching, Ready offline, Latest, the featured rows,
/// favorites and the categories — the same order as the Android app.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var latest: Load<[Video]> = .loading
    @State var categories: Load<[Category]> = .loading
    @State var featured: Load<CategoryContent> = .loading
    @State var refresh = 0

    var body: some View {
        let language = app.settings.current.languageCode
        let downloaded = app.downloads.sorted.filter { $0.isDone && !$0.video.isBible }.map(\.video)
        let continueWatching = app.progress.continueWatching
        let favorites = app.favorites.favorites

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                if !app.network.online { OfflineBanner(count: downloaded.count) { app.ui.open(.library) } }

                if let hero = latest.data?.first {
                    Hero(video: hero, row: latest.data ?? [])
                } else if latest.isLoading {
                    RoundedRectangle(cornerRadius: 16).fill(c.surface).aspectRatio(16 / 10, contentMode: .fit).padding(16)
                }

                if !continueWatching.isEmpty {
                    let row = continueWatching.map(\.video)
                    SectionHeader(title: t("home_continue_watching"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(continueWatching, id: \.video.id) { ContinueCard(video: $0.video, remainingMs: $0.remainingMs, row: row) }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if !downloaded.isEmpty {
                    VideoRow(title: t("common_ready_offline"), videos: downloaded) { app.ui.open(.library) }
                }
                if let rest = latest.data?.dropFirst(), !rest.isEmpty {
                    VideoRow(title: t("home_latest"), videos: Array(rest))
                }
                ForEach((featured.data?.sections ?? []).prefix(3)) { section in
                    VideoRow(title: section.title, videos: section.videos)
                }
                if !favorites.isEmpty {
                    VideoRow(title: t("home_your_favorites"), videos: favorites) { app.ui.open(.library, .favorites) }
                }
                if let list = categories.data, !list.isEmpty {
                    SectionHeader(title: t("nav_browse"))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 10) {
                            ForEach(list) { cat in
                                CategoryTile(category: cat) { app.ui.paths[.home, default: []].append(.category(cat.key)) }.frame(width: 150)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                if latest.isLoading && featured.isLoading { ForEach(0..<3, id: \.self) { _ in PlaceholderRow() } }
                if let failure = latest.failure {
                    Text(failure).font(.pBody).foregroundStyle(c.textSecondary).padding(24)
                }
                Spacer().frame(height: 24)
            }
        }
        .refreshable { refresh += 1; try? await Task.sleep(nanoseconds: 600_000_000) }
        .toolbar(.hidden, for: .navigationBar)
        .background(c.background.ignoresSafeArea())
        .task(id: "\(language)|\(refresh)") {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor in for await s in app.library.latest(language) { latest = s } }
                group.addTask { @MainActor in
                    for await s in app.library.rootCategories(language) {
                        categories = s
                    }
                }
            }
        }
        .task(id: "\(language)|\(categories.data?.first?.key ?? "")|\(refresh)") {
            // The first category's first rows are "Featured" (JW Broadcasting picks).
            guard let key = categories.data?.first?.key else { return }
            for await s in app.library.category(language, key) { featured = s }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("JW").font(.pHeadline).fontWeight(.black).foregroundStyle(c.accent)
            Text(" Pocket").font(.pHeadline).foregroundStyle(c.textPrimary)
            Spacer()
            Button { app.ui.paths[.home, default: []].append(.settings) } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 22)).foregroundStyle(c.textPrimary).frame(width: 44, height: 44)
            }
            .accessibilityLabel(t("nav_settings"))
        }
        .padding(.leading, 20).padding(.trailing, 8).padding(.top, 8)
    }
}

private struct Hero: View {
    let video: Video
    let row: [Video]
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        Button { app.openDetails(video, row: row) } label: {
            ZStack(alignment: .bottomLeading) {
                c.surface
                RemoteImage(url: video.posterUrl, maxPoints: 700)
                LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.93), location: 1)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("home_new_badge")).font(.pLabelSmall).foregroundStyle(c.accentOnImage).padding(.bottom, 2)
                    Text(video.title).font(.pTitleLarge).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                    Text(formatDuration(video.duration)).font(.pBodySmall).foregroundStyle(Color(hex: 0xDDDDDD))
                    Button { app.play(video, row: row) } label: {
                        Label(t("common_play"), systemImage: "play.fill").font(.pTitleSmall).foregroundStyle(.black)
                            .padding(.horizontal, 18).padding(.vertical, 9).background(.white, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 10)
                }
                .padding(16)
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .videoMenu(video, row: row)
        .padding(.horizontal, 16).padding(.vertical, 12)
    }
}

private struct OfflineBanner: View {
    let count: Int
    let action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "icloud.slash").foregroundStyle(c.textSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("home_offline_title")).font(.pTitleSmall).foregroundStyle(c.textPrimary)
                    Text(count > 0 ? tp("home_offline_ready", count) : t("home_offline_empty")).font(.pBodySmall).foregroundStyle(c.textSecondary)
                }
                Spacer()
            }
            .padding(14)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

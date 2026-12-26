import SwiftUI

/// What "Show me" on a What's new card opens.
enum FeatureAction {
    /// The Bible tab, with the guided tour to its Reading cycles ([RunsTourOverlay]).
    case bibleRuns
}

/// A feature greeted once with a What's new card: its [key] (saved once seen, so never reuse one), a
/// picture ([art]), a [title], two or three short [lines] (string keys) and what "Show me" opens
/// ([action]; nil = only Got it).
struct FeatureNews {
    let key: String
    let art: Art
    let title: String
    let lines: [String]
    var action: FeatureAction? = nil

    enum Art { case runs }
}

/// Every What's new card, oldest first. A new feature: one more entry here, its strings (Android's
/// strings_whats_new.xml, every language) and its action in [FeatureAction] if it has one.
enum WhatsNew {
    static let all: [FeatureNews] = [
        // Not "runs": the test builds before the rename showed that card, and this one (with the tour) must show again.
        FeatureNews(key: "reading_cycles", art: .runs, title: "whats_new_runs_title",
                    lines: ["whats_new_runs_line1", "whats_new_runs_line2", "whats_new_runs_line3"], action: .bibleRuns),
    ]
}

/// The first What's new card not seen yet, once the launch animation and the theme question are over.
/// Show me or "I'll explore it myself" puts it away for good. A fresh install has nothing new (AppModel marks every card seen).
struct WhatsNewOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        if let news = WhatsNew.all.first(where: { !app.settings.featuresSeen.contains($0.key) }) {
            ZStack {
                Color.black.opacity(0.5).ignoresSafeArea()
                GeometryReader { g in
                    ScrollView {
                        card(news).padding(24).frame(maxWidth: 420).frame(maxWidth: .infinity, minHeight: g.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
            .accessibilityAddTraits(.isModal)
            // The escape gesture puts it away like "I'll explore it myself".
            .accessibilityAction(.escape) { app.settings.markFeaturesSeen([news.key]) }
            .transition(.opacity)
        }
    }

    private func card(_ news: FeatureNews) -> some View {
        VStack(spacing: 0) {
            switch news.art {
            case .runs: RunsArt()
            }
            Text(t("whats_new_label").uppercased(with: L10n.locale)).font(.pLabelSmall.weight(.bold)).foregroundStyle(c.onAccent)
                .padding(.horizontal, 10).padding(.vertical, 3).background(c.accent, in: Capsule()).padding(.top, 18)
            Text(t(news.title)).font(.pHeadlineSmall).foregroundStyle(c.textPrimary).multilineTextAlignment(.center).padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(news.lines.enumerated()), id: \.offset) { i, line in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        // The bullets take run colours: blue, green, yellow.
                        Circle().fill(runColor([2, 1, 0][i % 3])).frame(width: 8, height: 8)
                        Text(t(line)).font(.pBody).foregroundStyle(c.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 14)
            // The big button: Show me (the tour) when the card has one, else Got it.
            Button {
                app.settings.markFeaturesSeen([news.key])
                if let action = news.action { run(action) }
            } label: {
                Text(t(news.action != nil ? "whats_new_show_me" : "tour_done")).font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.onAccent)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 48).background(c.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .padding(.top, 24)
            if news.action != nil {
                Button { app.settings.markFeaturesSeen([news.key]) } label: {
                    Text(t("whats_new_explore_myself")).font(.pLabelLarge).foregroundStyle(c.accent).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 16)
        .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func run(_ action: FeatureAction) {
        switch action {
        case .bibleRuns:
            app.ui.details = nil
            app.ui.expanded = false
            // The Bible tab at its start, where the tour lights ⋮.
            app.ui.open(.bible)
            app.ui.runs.window = nil
            app.ui.tourMenuFrame = .zero
            app.ui.tour = .menu
        }
    }
}

/// Runs: three rings in run colours, each a run part way round, with the run flag in the middle.
private struct RunsArt: View {
    @Environment(\.pocket) private var c
    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let inset = 4.5 + Double(i) * 13
                let fraction = [0.82, 0.58, 0.34][i]
                Circle().stroke(c.surfaceHighest, lineWidth: 9).padding(inset)
                Circle().trim(from: 0, to: fraction).stroke(runColor([2, 1, 0][i]), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(inset)
            }
            Image(systemName: "flag.fill").font(.system(size: 22)).foregroundStyle(c.textPrimary)
        }
        .frame(width: 112, height: 112)
        .accessibilityHidden(true)
    }
}

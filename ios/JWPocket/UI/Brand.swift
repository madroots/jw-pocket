import SwiftUI

/// Asked once (first start): pick a colour theme. Each tap shows it on the whole app at once;
/// Continue keeps the one shown. Settings › Theme changes it later.
struct ThemePickerView: View {
    @Environment(AppModel.self) private var app
    @State var shown: PocketPalette = .charcoal

    var body: some View {
        let c = shown
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(t("theme_pick_title")).font(.pHeadlineSmall).foregroundStyle(c.textPrimary)
                Text(t("theme_pick_body")).font(.pBody).foregroundStyle(c.textSecondary).padding(.top, 4).padding(.bottom, 16)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(PocketPalette.allCases) { p in
                        ThemeCard(palette: p, selected: p == shown, frame: c) {
                            withAnimation(.easeInOut(duration: 0.25)) { shown = p; app.ui.previewPalette = p }
                        }
                    }
                }
                Button {
                    app.settings.update { $0.theme = shown.rawValue }
                    app.ui.previewPalette = nil
                } label: {
                    Text(t("theme_pick_done")).font(.pTitleMedium).foregroundStyle(c.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 48).background(c.accent, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(PressStyle())
                .padding(.top, 16)
            }
            .padding(20)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(20)
        }
        .onAppear { shown = app.palette }
    }
}

/// A theme as a little screen in its own colours.
private struct ThemeCard: View {
    let palette: PocketPalette
    let selected: Bool
    let frame: PocketPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Capsule().fill(palette.textPrimary).frame(width: 44, height: 8)
                    RoundedRectangle(cornerRadius: 4).fill(palette.surfaceHigh).frame(height: 14)
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 4).fill(palette.surfaceHighest).frame(height: 14)
                        Circle().fill(palette.accent).frame(width: 16, height: 16)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
                .background(palette.background, in: RoundedRectangle(cornerRadius: 11))
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(palette.label).font(.pTitleSmall).foregroundStyle(frame.textPrimary)
                        Text(t(palette.light ? "theme_kind_light" : "theme_kind_dark")).font(.pBodySmall).foregroundStyle(frame.textSecondary)
                    }
                    Spacer()
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(frame.accent) }
                }
                .padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 2)
            }
            .padding(6)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? frame.accent : frame.surfaceHighest, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The launcher icon drawn in SwiftUI: a phone in a navy pinstripe suit's breast pocket.
struct PocketIcon: View {
    /// 0 = in the pocket, 1 = popped out and flying at you.
    var pop: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let u = min(g.size.width, g.size.height) / 108
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(hex: 0x283048), Color(hex: 0x121521)], startPoint: .topLeading, endPoint: .bottomTrailing)
                // Pinstripes
                Path { p in for i in stride(from: 3.0, to: 108, by: 7) { p.move(to: CGPoint(x: i * u, y: 0)); p.addLine(to: CGPoint(x: i * u, y: 108 * u)) } }
                    .stroke(Color.white.opacity(0.07), lineWidth: 0.6 * u)
                // Lapel
                Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: 22 * u, y: 0)); p.addLine(to: CGPoint(x: 0, y: 58 * u)); p.closeSubpath() }
                    .fill(LinearGradient(colors: [Color(hex: 0x323B57), Color(hex: 0x232A3F)], startPoint: .leading, endPoint: .trailing))
                // Phone, hidden below the pocket mouth until it pops out.
                phone(u)
                    .rotationEffect(.degrees(Double(-8 * (1 - pop))), anchor: UnitPoint(x: 0.5, y: 49.5 / 108))
                    .offset(y: -pop * 30 * u)
                    .scaleEffect(1 + pop * 1.6, anchor: UnitPoint(x: 0.5, y: 0.45))
                    .mask(alignment: .topLeading) {
                        Path { p in
                            p.move(to: .zero); p.addLine(to: CGPoint(x: 108 * u, y: 0))
                            p.addLine(to: CGPoint(x: 108 * u, y: (57.81 + pop * 60) * u)); p.addLine(to: CGPoint(x: 0, y: (68.19 + pop * 60) * u)); p.closeSubpath()
                        }
                    }
                // Pocket welt
                welt(u).opacity(Double(1 - pop))
            }
            .frame(width: 108 * u, height: 108 * u)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func phone(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5 * u).fill(Color(hex: 0x0B0C10)).frame(width: 28 * u, height: 46 * u).offset(x: 40 * u, y: 26.5 * u)
            RoundedRectangle(cornerRadius: 3.4 * u).fill(Color(hex: 0xFF3D5A)).frame(width: 24 * u, height: 42 * u).offset(x: 42 * u, y: 28.5 * u)
            Image(systemName: "play.fill").font(.system(size: 9 * u)).foregroundStyle(.white).offset(x: 51.3 * u, y: 38.6 * u)
            Capsule().fill(Color(hex: 0x0B0C10)).frame(width: 8 * u, height: 1.6 * u).offset(x: 50 * u, y: 30.5 * u)
        }
        .frame(width: 108 * u, height: 108 * u, alignment: .topLeading)
    }

    private func welt(_ u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            quad(u, [(28.6, 68.1), (80.6, 63.1), (81.4, 71.3), (29.4, 76.3)]).fill(Color.black.opacity(0.35))
            quad(u, [(28, 65.5), (80, 60.5), (80.8, 68.7), (28.8, 73.7)]).fill(Color(hex: 0x2F3852))
            quad(u, [(28, 65.5), (80, 60.5), (80.15, 62.1), (28.15, 67.1)]).fill(Color.white.opacity(0.18))
            Path { p in p.move(to: CGPoint(x: 30.5 * u, y: 67.7 * u)); p.addLine(to: CGPoint(x: 76.5 * u, y: 63.25 * u)) }
                .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 0.8 * u, lineCap: .round, dash: [1.87 * u, 1.53 * u]))
        }
    }

    private func quad(_ u: CGFloat, _ pts: [(CGFloat, CGFloat)]) -> Path {
        Path { p in
            p.move(to: CGPoint(x: pts[0].0 * u, y: pts[0].1 * u))
            for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0 * u, y: q.1 * u)) }
            p.closeSubpath()
        }
    }
}

/// The launch animation: the phone pops out of the pocket and flies at you until its screen
/// becomes the app. Skipped when Reduce Motion is on.
struct SplashView: View {
    let onDone: () -> Void
    @State var pop: CGFloat = 0
    @State var fade = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(hex: 0x121521).ignoresSafeArea()
            PocketIcon(pop: pop).frame(width: 180, height: 180).clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
                .scaleEffect(1 + pop * 3)
        }
        .opacity(fade)
        .allowsHitTesting(fade > 0.5)
        .task {
            if reduceMotion { onDone(); return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            withAnimation(.easeIn(duration: 0.55)) { pop = 1 }
            try? await Task.sleep(nanoseconds: 400_000_000)
            withAnimation(.easeOut(duration: 0.25)) { fade = 0 }
            try? await Task.sleep(nanoseconds: 260_000_000)
            onDone()
        }
    }
}

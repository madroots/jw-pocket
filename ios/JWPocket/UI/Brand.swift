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
            let card = VStack(alignment: .leading, spacing: 0) {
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
            // Five themes don't fit a small iPhone's height: then the card scrolls.
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }.scrollBounceBehavior(.basedOnSize)
            }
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

/// The app icon's mark drawn in SwiftUI: an open book under a brass play button
/// (the paths of the icon's 1024-unit master, `ios.svg`). [press] scales the play button.
struct PocketMark: View, Animatable {
    var press: CGFloat = 1
    var lift: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(press, lift) }
        set { press = newValue.first; lift = newValue.second }
    }

    var body: some View {
        Canvas { ctx, size in
            let u = min(size.width, size.height) / 1024
            ctx.translateBy(x: (size.width - 1024 * u) / 2, y: (size.height - 1024 * u) / 2)
            ctx.scaleBy(x: u, y: u)
            var pages = ctx
            pages.translateBy(x: 0, y: lift)
            pages.fill(Self.page(spine: 502.72, outer: 240.56), with: .color(Color(hex: 0xFFF8EA)))
            pages.fill(Self.page(spine: 521.28, outer: 783.44), with: .color(Color(hex: 0xF1E6D2)))
            var play = ctx
            play.translateBy(x: 512, y: 361.2)
            play.scaleBy(x: press, y: press)
            play.translateBy(x: -512, y: -361.2)
            play.fill(Path(ellipseIn: CGRect(x: 375.12, y: 224.32, width: 273.76, height: 273.76)), with: .color(Color(hex: 0xF2B850)))
            play.fill(Self.triangle, with: .color(Color(hex: 0x1F2B4D)))
        }
    }

    /// One page: from the spine out to [outer], the top and bottom edges curving up towards the spine.
    private static func page(spine: CGFloat, outer: CGFloat) -> Path {
        // The left page's control points, mirrored for the right one.
        let d: (CGFloat) -> CGFloat = { x in spine + (x - 502.72) * (outer < spine ? 1 : -1) }
        var p = Path()
        p.move(to: CGPoint(x: spine, y: 574.64))
        p.addCurve(to: CGPoint(x: outer, y: 530.56), control1: CGPoint(x: d(433.12), y: 523.6), control2: CGPoint(x: d(326.4), y: 509.68))
        p.addLine(to: CGPoint(x: outer, y: 757.92))
        p.addCurve(to: CGPoint(x: spine, y: 802), control1: CGPoint(x: d(326.4), y: 737.04), control2: CGPoint(x: d(433.12), y: 748.64))
        p.closeSubpath()
        return p
    }

    private static let triangle: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 484.05, y: 304.13))
        p.addLine(to: CGPoint(x: 572.58, y: 353.31))
        p.addCurve(to: CGPoint(x: 572.58, y: 369.09), control1: CGPoint(x: 581.38, y: 358.2), control2: CGPoint(x: 581.38, y: 364.2))
        p.addLine(to: CGPoint(x: 484.05, y: 418.27))
        p.addCurve(to: CGPoint(x: 469.85, y: 409.92), control1: CGPoint(x: 475.24, y: 423.16), control2: CGPoint(x: 469.85, y: 419.99))
        p.addLine(to: CGPoint(x: 469.85, y: 312.48))
        p.addCurve(to: CGPoint(x: 484.05, y: 304.13), control1: CGPoint(x: 469.85, y: 302.41), control2: CGPoint(x: 475.24, y: 299.24))
        p.closeSubpath()
        return p
    }()
}

/// The launch animation: on the icon's navy, the play button presses in and pops, the pages
/// lift, then the mark grows and fades into the app. Skipped when Reduce Motion is on.
struct SplashView: View {
    let onDone: () -> Void
    @State var press: CGFloat = 1
    @State var lift: CGFloat = 0
    @State var grow: CGFloat = 1
    @State var fade = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(hex: 0x1F2B4D).ignoresSafeArea()
            PocketMark(press: press, lift: lift).frame(width: 200, height: 200).scaleEffect(grow)
        }
        .opacity(fade)
        .allowsHitTesting(fade > 0.5)
        .task {
            if reduceMotion { onDone(); return }
            try? await Task.sleep(nanoseconds: 120_000_000)
            withAnimation(.easeInOut(duration: 0.1)) { press = 0.86 }
            withAnimation(.easeInOut(duration: 0.32)) { lift = -20 }
            try? await Task.sleep(nanoseconds: 100_000_000)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { press = 1 }
            try? await Task.sleep(nanoseconds: 220_000_000)
            withAnimation(.easeInOut(duration: 0.3)) { lift = 0 }
            withAnimation(.easeIn(duration: 0.4)) { grow = 1.6 }
            withAnimation(.easeOut(duration: 0.35)) { fade = 0 }
            try? await Task.sleep(nanoseconds: 380_000_000)
            onDone()
        }
    }
}

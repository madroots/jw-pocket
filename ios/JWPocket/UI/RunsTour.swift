import SwiftUI

/// The guided tour that "Show me" on the reading cycles What's new card starts, over the Bible tab:
/// the screen dimmed except for ⋮ with a hint; a tap opens the tour's own copy of the ⋮ menu (iOS can't
/// open or light its system menu from code) with the Reading cycles entry lit; a tap there opens the
/// Reading cycles sheet, which shows the last hint itself ([TourSheetHint]). Skip on every step; only the
/// lit spot answers taps. It runs once: the card that starts it is marked seen when it's tapped.
struct RunsTourOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    private static let menuWidth: CGFloat = 264
    /// A row of the menu copy; it grows with the text size.
    @ScaledMetric(relativeTo: .callout) var rowHeight: CGFloat = 58

    var body: some View {
        if let step = app.ui.tour, step != .sheet {
            GeometryReader { g in
                let origin = g.frame(in: .global).origin
                // No frame yet (the Bible tab is just opening): only the dim, for a moment.
                let button: CGRect? = app.ui.tourMenuFrame.isEmpty ? nil : app.ui.tourMenuFrame.offsetBy(dx: -origin.x, dy: -origin.y)
                ZStack(alignment: .topLeading) {
                    if step == .menu {
                        menuStep(button, g.size)
                    } else {
                        entryStep(button ?? CGRect(x: g.size.width - 60, y: 60, width: 44, height: 44), g.size)
                    }
                    Button { app.ui.tour = nil } label: {
                        Text(t("tour_skip")).font(.pTitleMedium).foregroundStyle(c.textPrimary)
                            .padding(.horizontal, 22).frame(minHeight: 44).background(c.surfaceHigh, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    // Above the tab bar.
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 124)
                }
            }
            .ignoresSafeArea()
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { app.ui.tour = nil }
            .transition(.opacity)
        }
    }

    /// Step 1: everything dim but ⋮.
    @ViewBuilder private func menuStep(_ button: CGRect?, _ size: CGSize) -> some View {
        let hole = button.map { $0.insetBy(dx: -3, dy: -3) }
        Dim(hole: hole, corner: (hole?.width ?? 0) / 2)
        if let hole {
            Target(frame: hole, corner: hole.width / 2, label: t("tour_runs_menu")) { app.ui.tour = .entry }
            hint(t("tour_runs_menu"), under: hole)
        }
    }

    /// Step 2: the menu as it opens under ⋮, its Reading cycles entry lit.
    @ViewBuilder private func entryStep(_ button: CGRect, _ size: CGSize) -> some View {
        let width = min(Self.menuWidth, size.width - 24)
        let x = min(button.maxX, size.width - 12) - width
        let y = button.maxY + 6
        let entry = CGRect(x: x, y: y, width: width, height: rowHeight)
        let current = app.runs.state.current
        Dim(hole: nil, corner: 0)
        VStack(spacing: 0) {
            MenuRow(title: t("runs_title"), detail: [t("runs_menu_detail"), current?.name].compactMap { $0 }.joined(separator: " · "),
                    icon: "flag", height: rowHeight)
            MenuRow(title: t("library_history"), detail: t("history_menu_detail"), icon: "clock.arrow.circlepath", height: rowHeight)
                .opacity(0.3)
        }
        .frame(width: width)
        .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .offset(x: x, y: y)
        .accessibilityHidden(true)
        Target(frame: entry, corner: 14, label: t("tour_runs_entry")) {
            app.ui.runs.window = .picker
            app.ui.tour = .sheet
        }
        hint(t("tour_runs_entry"), under: entry)
    }

    /// The hint under the lit spot, at the right edge (⋮ and its menu are there).
    private func hint(_ text: String, under target: CGRect) -> some View {
        TourBubble(text: text)
            .frame(maxWidth: 300, alignment: .trailing)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, target.maxY + 14).padding(.horizontal, 16)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The dim over the whole screen, with a [hole] where the lit spot is. It swallows every tap.
private struct Dim: View {
    let hole: CGRect?
    let corner: CGFloat

    var body: some View {
        GeometryReader { g in
            Path { path in
                path.addRect(CGRect(origin: .zero, size: g.size))
                if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner)) }
            }
            .fill(Color.black.opacity(0.7), style: FillStyle(eoFill: true))
        }
        .contentShape(Rectangle())
        .onTapGesture {}
        .accessibilityHidden(true)
    }
}

/// The lit spot: a ring in the accent colour, a second ring that grows and fades ("here"), and the tap.
private struct Target: View {
    @Environment(\.pocket) private var c
    let frame: CGRect
    let corner: CGFloat
    let label: String
    let action: () -> Void
    @State var pulse = false

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(c.accent, lineWidth: 2.5)
                RoundedRectangle(cornerRadius: corner + 8, style: .continuous).stroke(c.accent, lineWidth: 2)
                    .padding(pulse ? -10 : 0).opacity(pulse ? 0 : 0.6)
                    .animation(.easeOut(duration: 1.1).repeatForever(autoreverses: false), value: pulse)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: frame.minY)
        .accessibilityLabel(label)
        .onAppear { pulse = true }
    }
}

/// One row of the tour's copy of the ⋮ menu: title and detail, the icon at the right like iOS menus.
private struct MenuRow: View {
    @Environment(\.pocket) private var c
    let title: String
    let detail: String
    let icon: String
    let height: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pBodyLarge).foregroundStyle(c.textPrimary).lineLimit(1)
                Text(detail).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(c.textPrimary)
        }
        .padding(.horizontal, 16).frame(height: height)
    }
}

/// A hint of the tour: a few words on the accent colour, with an optional button under them.
struct TourBubble: View {
    @Environment(\.pocket) private var c
    let text: String
    var action: String? = nil
    var onAction: () -> Void = {}

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(text).font(.pTitleMedium).foregroundStyle(c.onAccent).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: action != nil ? CGFloat.infinity : nil, alignment: .leading)
            if let action {
                Button(action: onAction) {
                    Text(action).font(.pLabelLarge.weight(.bold)).foregroundStyle(c.onAccent).frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, action != nil ? 0 : 12)
        .background(c.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The tour's last step, at the top of the Reading cycles sheet: what the sheet is for, and Got it.
struct TourSheetHint: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.ui.tour == .sheet {
            TourBubble(text: t("tour_runs_sheet"), action: t("tour_done")) { withAnimation(.easeOut(duration: 0.2)) { app.ui.tour = nil } }
                .padding(.horizontal, 16).padding(.bottom, 16)
                .transition(.opacity)
        }
    }
}

import SwiftUI
import UIKit

// MARK: - Colours, names, dates

private let total = RunsState.totalChapters
/// " / 1189" that never breaks from the count before it.
private let ofTotal = "\u{00A0}/\u{00A0}\(RunsState.totalChapters)"

/// A run's colour (one of JW Library's highlight colours).
func runColor(_ index: Int) -> Color { Color(hex: RunColors.rgb[RunColors.valid(index)]) }

/// A run colour for small marks (ticks, rings): darker on light themes, a touch lighter on dark ones, so it reads on the tile.
func runInk(_ color: Color, _ c: PocketPalette) -> Color { c.light ? color.blend(0, 0.4) : color.blend(1, 0.15) }

extension Color {
    /// This colour [amount] of the way to grey level [level] (0 black, 1 white).
    func blend(_ level: Double, _ amount: Double) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func mix(_ v: CGFloat) -> Double { Double(v) + (level - Double(v)) * amount }
        return Color(.sRGB, red: mix(r), green: mix(g), blue: mix(b), opacity: Double(a))
    }
}

/// A heard chapter's tile.
func runFill(_ color: Color, _ c: PocketPalette) -> Color { color.opacity(c.light ? 0.34 : 0.24) }

/// A year mixes runs: grey instead of a run's colour.
func yearColor(_ c: PocketPalette) -> Color { Color(hex: c.light ? 0x8B909A : 0xC3C8D2) }

/// Dark marks on run colours (every run colour is light enough).
let onRunColor = Color(hex: 0x14161B)

/// A run colour as used inside sentences ("stays blue").
func runColourName(_ index: Int) -> String {
    t(["runs_colour_yellow", "runs_colour_green", "runs_colour_blue", "runs_colour_pink", "runs_colour_orange", "runs_colour_purple"][RunColors.valid(index)])
}

private func namedAfterYear(_ run: ReadingRun) -> Bool { run.name.range(of: "^\\d{4}", options: .regularExpression) != nil }

/// A run inside a sentence: "run 2026" for runs named after a year, otherwise its name ("Run 1").
func runLabel(_ run: ReadingRun) -> String { namedAfterYear(run) ? t("runs_run_year", run.name) : run.name }

/// A run on its own (titles, lists): "Run 2026" for runs named after a year, otherwise its name.
func runTitle(_ run: ReadingRun) -> String { namedAfterYear(run) ? t("runs_run_year_title", run.name) : run.name }

/// Dates in the app language from a template ("dMMMyyyy"), one formatter per template and language.
@MainActor
enum RunDates {
    private static var formatters: [String: DateFormatter] = [:]

    static func format(_ ms: Int64, _ template: String) -> String {
        let key = template + "|" + L10n.language
        let f = formatters[key] ?? {
            let f = DateFormatter()
            // The app's language with the phone's region ("6 Jan 2025" for English in Britain).
            f.locale = Locale(identifier: L10n.language + (Locale.current.region.map { "_" + $0.identifier } ?? ""))
            f.setLocalizedDateFormatFromTemplate(template)
            formatters[key] = f
            return f
        }()
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// "5 Jan – 2 Nov 2025" (the year once when both dates are in it).
    static func span(_ run: ReadingRun) -> String {
        let end = run.endedAt ?? run.startedAt
        let sameYear = RunsState.yearOf(run.startedAt) == RunsState.yearOf(end)
        return format(run.startedAt, sameYear ? "dMMM" : "dMMMyyyy") + " – " + format(end, "dMMMyyyy")
    }
}

/// Calendar days from [start] to [end], both days counted (a run started and finished on one day: 1).
func calendarDays(_ start: Int64, _ end: Int64) -> Int {
    let cal = Calendar(identifier: .gregorian)
    let a = cal.startOfDay(for: Date(timeIntervalSince1970: Double(start) / 1000))
    let b = cal.startOfDay(for: Date(timeIntervalSince1970: Double(end) / 1000))
    return max(cal.dateComponents([.day], from: a, to: b).day ?? 0, 0) + 1
}

// MARK: - What the grids show

/// What the Bible screens show for the run view: the chapters [heard] (filled in [color]). [run] is the
/// past run looked at, [year] the year looked at; both nil = now. [legend]: the heard swatch's label (nil = "heard").
struct GridLens {
    let view: RunView
    let heard: Set<Int>
    let color: Color
    let run: ReadingRun?
    let year: Int?
    let legend: String?
    var isCurrent: Bool { view == .current }

    static func of(_ runs: RunsState, _ view: RunView, _ c: PocketPalette) -> GridLens {
        switch view {
        case .run(let id):
            // A run current again (Undo) is now.
            if let run = runs.run(id), !run.isCurrent { return GridLens(view: view, heard: Set(runs.marks(id).keys), color: runColor(run.color), run: run, year: nil, legend: run.name) }
        case .year(let year):
            return GridLens(view: view, heard: runs.yearHeard(year), color: yearColor(c), run: nil, year: year, legend: String(year))
        case .current:
            break
        }
        return GridLens(view: .current, heard: runs.currentHeard, color: runColor(runs.current?.color ?? RunColors.first), run: nil, year: nil, legend: nil)
    }

    var heardLabel: String { legend.map { t("runs_legend_heard_in", $0) } ?? t("bible_legend_heard") }
}

/// The colour of the frame round the screen while looking back; nil = now (no frame).
func pastColor(_ runs: RunsState, _ view: RunView, _ c: PocketPalette) -> Color? {
    switch view {
    case .run(let id): return runs.run(id).flatMap { $0.isCurrent ? nil : runColor($0.color) }
    case .year: return yearColor(c)
    case .current: return nil
    }
}

// MARK: - Looking back: the bar and the frame

/// The bar at the top while looking back at a past run or a year: what is shown, and Back to now.
/// It goes with the frame round the whole screen (PastFrame).
struct PastBanner: View {
    let lens: GridLens
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let title: String = lens.run.map { t("runs_viewing_title", runTitle($0)) } ?? t("runs_viewing_title", lens.year.map(String.init) ?? "")
        let detail: String = lens.run.map(RunDates.span) ?? tp("runs_year_detail", lens.heard.count)
        HStack(spacing: 10) {
            Image(systemName: lens.run != nil ? "flag.fill" : "calendar").font(.system(size: 14, weight: .semibold)).foregroundStyle(onRunColor)
                .frame(width: 30, height: 30).background(lens.color, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                // The button's label comes first ("Späť na dnešok"); the title gives way: smaller, then a second line.
                Text(title).font(.pTitleSmall).foregroundStyle(c.textPrimary).lineLimit(2).minimumScaleFactor(0.85)
                Text(detail).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1)
            }
            // What the title always keeps, whatever the text size (then the button's label shortens).
            .frame(minWidth: 96, alignment: .leading)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            Button { withAnimation(.easeOut(duration: 0.2)) { app.ui.runs.view = .current } } label: {
                Label(t("runs_back_to_now"), systemImage: "arrow.forward").font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.background)
                    .lineLimit(1).padding(.leading, 10).padding(.trailing, 14).frame(minHeight: 40).background(c.textPrimary, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .frame(minHeight: 44)
            .layoutPriority(1)
        }
        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 6)
        .background(lens.color.opacity(c.light ? 0.16 : 0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(lens.color.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}

/// The run colour round the whole screen while looking back, so nobody forgets they are in the past.
/// It follows the screen's own rounded corners where the iPhone model is known.
struct PastFrame: View {
    let color: Color

    var body: some View {
        Group {
            if let radius = ScreenCorners.radius {
                RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(color, lineWidth: 4)
            } else {
                // Corners unknown: a rounded frame that fades inwards, so a rounded screen cutting its corners off doesn't show.
                ZStack {
                    ForEach(0..<10, id: \.self) { i in
                        let fade = 1 - Double(i) / 10
                        RoundedRectangle(cornerRadius: max(ScreenCorners.softRadius - Double(i), 0), style: .continuous)
                            .strokeBorder(color.opacity(fade * fade), lineWidth: 1)
                            .padding(Double(i))
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The display's corner radius in points: iOS doesn't say it (only a private call does), so it comes
/// from the screen size of each iPhone model. Nil = unknown (a newer model): a soft frame instead.
@MainActor
enum ScreenCorners {
    static let softRadius = 56.0

    static let radius: Double? = {
        let screen = UIScreen.main
        // By the panel's pixels, so Display Zoom (fewer, bigger points) doesn't fool it.
        let native = screen.nativeBounds.size
        // The corner radius and the screen's width, in points at the standard (not zoomed) size.
        let spec: (corner: Double, width: Double)
        switch Int(max(native.width, native.height)) {
        case 1136, 1334, 1920, 2208: return 0                // Home button: square corners.
        case 2436: spec = (39, 375)               // X, XS, 11 Pro
        case 2688: spec = (39, 414)               // XS Max, 11 Pro Max
        case 1792: spec = (41.5, 414)             // XR, 11
        case 2340: spec = (44, 375)               // 12 mini, 13 mini
        case 2532: spec = (47.33, 390)            // 12, 12 Pro, 13, 13 Pro, 14, 16e
        case 2778: spec = (53.33, 428)            // 12 Pro Max, 13 Pro Max, 14 Plus
        case 2556: spec = (55, 393)               // 14 Pro, 15, 15 Pro, 16
        case 2796: spec = (55, 430)               // 14 Pro Max, 15 Plus, 15 Pro Max, 16 Plus
        case 2622: spec = (62, 402)               // 16 Pro, 17, 17 Pro
        case 2868: spec = (62, 440)               // 16 Pro Max, 17 Pro Max
        default: return nil
        }
        // Display Zoom shows fewer, bigger points: the same corner is fewer of them.
        return spec.corner * Double(min(screen.bounds.width, screen.bounds.height)) / spec.width
    }()
}

// MARK: - Boxes and cards on the Bible tab

/// A box on the Bible tab: a big [value] (with "/ 1189" when [ofTotal]), a [dot] and a [label] under it.
struct StatBox: View {
    let value: String
    var ofTotal = false
    let label: String
    var dot: Color? = nil
    var tint: Color? = nil
    @Environment(\.pocket) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value).font(.pTitleLarge).foregroundStyle(c.textPrimary)
                if ofTotal { Text(verbatim: "/ \(total)").font(.pBodySmall).foregroundStyle(c.textSecondary) }
            }
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
                Text(label).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.surfaceHigh)
                if let tint { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(0.12)) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The two boxes while looking back: how much of the run (or year) was heard, and over how many days.
struct PastStats: View {
    let runs: RunsState
    let lens: GridLens

    var body: some View {
        HStack(spacing: 8) {
            if let run = lens.run {
                let count = runs.count(run.id)
                let complete = count >= total
                // A whole Bible ends with its last chapter heard; a run left unfinished ends when the next one started.
                let end = (complete ? runs.lastHeardAt(run.id) : nil) ?? run.endedAt ?? run.startedAt
                let days = calendarDays(run.startedAt, end)
                StatBox(value: "\(count)", ofTotal: true, label: t(complete ? "runs_whole_bible_label" : "runs_heard_label", run.name), dot: lens.color, tint: lens.color)
                StatBox(value: "\(days)", label: tp(complete ? "runs_days_finished" : "runs_days_ended", days, RunDates.format(end, "dMMM")))
            } else if let year = lens.year {
                let days = runs.yearDays(year)
                StatBox(value: "\(lens.heard.count)", ofTotal: true, label: t("runs_heard_label", String(year)), dot: lens.color, tint: lens.color)
                StatBox(value: "\(days)", label: tp("runs_days_listened", days))
            }
        }
    }
}

/// A filled button in the app's accent (buttons are the app's; only a run's own marks take its colour).
private struct AccentPill: View {
    let label: String
    let action: () -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        Button(action: action) {
            Text(label).font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.onAccent).lineLimit(1)
                .padding(.horizontal, 18).frame(minHeight: 44).background(c.accent, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// The Bible tab in January, once a year: start a run named after the new year?
struct NewYearCard: View {
    let year: Int
    let current: ReadingRun
    let color: Int
    let onStart: () -> Void
    let onDismiss: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t("runs_new_year").uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(runInk(runColor(color), c))
            Text(t("runs_new_year_title", String(year))).font(.pTitleMedium).foregroundStyle(c.textPrimary).padding(.top, 4).padding(.trailing, 36)
                .accessibilityAddTraits(.isHeader)
            Text(t("runs_offer_body", current.name)).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.top, 2)
            HStack(spacing: 8) {
                AccentPill(label: t("runs_start_named", String(year)), action: onStart)
                Button(t("runs_not_now"), action: onDismiss).font(.pLabelLarge).foregroundStyle(c.textSecondary).frame(minHeight: 44).padding(.horizontal, 8)
            }
            .padding(.top, 10)
        }
        .padding(.leading, 16).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(c.textMuted).frame(width: 44, height: 44) }
                .accessibilityLabel(t("runs_dismiss"))
        }
        .padding(.top, 8)
    }
}

/// Every chapter of the current run heard: well done, and a new run is offered (once).
struct CompleteCard: View {
    let run: ReadingRun
    let finishedAt: Int64
    let onStart: () -> Void
    let onDismiss: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        let tint = runColor(run.color)
        let days = calendarDays(run.startedAt, finishedAt)
        VStack(alignment: .leading, spacing: 0) {
            Text(t("runs_complete_label").uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(runInk(tint, c))
            Text(t("runs_complete_title", run.name)).font(.pTitleLarge).foregroundStyle(c.textPrimary).padding(.top, 6).padding(.trailing, 72)
                .accessibilityAddTraits(.isHeader)
            Text(tp("runs_complete_detail", days, total, RunDates.format(run.startedAt, "dMMMyyyy"), RunDates.format(finishedAt, "dMMMyyyy")))
                .font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.top, 2)
            HStack(spacing: 8) {
                AccentPill(label: t("runs_start_new"), action: onStart)
                Button(t("runs_not_now"), action: onDismiss).font(.pLabelLarge).foregroundStyle(c.textSecondary).frame(minHeight: 44).padding(.horizontal, 8)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(c.surfaceHigh)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.08), .clear], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .overlay(alignment: .topTrailing) { Confetti(color: tint).frame(width: 84, height: 60).padding(.top, 12).padding(.trailing, 14) }
        .padding(.top, 16)
    }
}

private struct Confetti: View {
    let color: Color
    var body: some View {
        Canvas { ctx, size in
            let unit = size.width / 84
            let dots: [(Double, Double, Color, Double)] = [
                (8, 30, color, 4), (22, 10, runColor(0), 3), (40, 26, runColor(4), 3.5), (58, 8, color, 2.5),
                (70, 34, runColor(1), 3), (50, 48, runColor(5), 2.5), (30, 46, runColor(2), 3), (78, 14, runColor(3), 2.5),
            ]
            for (x, y, c, r) in dots {
                ctx.fill(Path(ellipseIn: CGRect(x: (x - r) * unit, y: (y - r) * unit, width: 2 * r * unit, height: 2 * r * unit)), with: .color(c))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The Runs sheet

/// ⋮ › Reading cycles: Now, the runs before it and the calendar years (a tap looks back at it: the screens show
/// what was heard then), and "Archive this run and start a new one". Each run's pencil renames,
/// recolours or deletes it; looking back changes nothing.
struct RunsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c

    var body: some View {
        let runs = app.runs.state
        let view = app.ui.runs.view
        let years = runs.years().reversed().map { ($0, runs.yearHeard($0).count) }
        let current = runs.current
        let nowCount = current.map { runs.count($0.id) } ?? 0
        let since = current.map { " · " + t("runs_since", RunDates.format($0.startedAt, "dMMMyyyy")) } ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // The guided tour ends here, with a last word.
                TourSheetHint()
                Text(t("runs_title")).font(.pTitleLarge).foregroundStyle(c.textPrimary).padding(.horizontal, 24).accessibilityAddTraits(.isHeader)
                Text(t("runs_picker_subtitle")).font(.pBody).foregroundStyle(c.textSecondary).padding(.horizontal, 24).padding(.top, 4)
                    .fixedSize(horizontal: false, vertical: true)
                PickRow(color: runColor(current?.color ?? RunColors.first), title: t("runs_now"),
                        tag: current.map { runLabel($0).uppercased(with: L10n.locale) },
                        detail: "\(nowCount)\(ofTotal)\(since)",
                        trailing: nil, selected: view == .current, editLabel: current.map { t("runs_edit", runTitle($0)) },
                        onClick: { pick(.current) }, onEdit: current.map { run -> () -> Void in { app.ui.runs.editing = run.id } })
                    .padding(.top, 14)
                if !runs.past.isEmpty {
                    SheetSectionTitle(text: t("runs_earlier"))
                    ForEach(runs.past) { run in
                        let count = runs.count(run.id)
                        PickRow(color: runColor(run.color), title: runTitle(run), tag: nil,
                                detail: RunDates.span(run) + " · " + (count >= total ? t("runs_whole_bible") : "\(count)\(ofTotal)"),
                                trailing: t("common_percent", count * 100 / total), selected: view == .run(run.id), editLabel: t("runs_edit", runTitle(run)),
                                onClick: { pick(.run(run.id)) }, onEdit: { app.ui.runs.editing = run.id })
                    }
                }
                if !years.isEmpty {
                    SheetSectionTitle(text: t("runs_by_year"))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(years, id: \.0) { item in
                            YearChip(year: item.0, count: item.1, selected: view == .year(item.0)) { pick(.year(item.0)) }
                        }
                    }
                    .padding(.horizontal, 22)
                }
                Button { app.ui.runs.window = .newRun } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
                        // Before the first chapter there is no run yet, so nothing to archive.
                        Text(t(current != nil ? "runs_new_run" : "runs_start_new")).font(.pLabelLarge).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(c.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 13).padding(.vertical, 4)
                    .background(c.surfaceHighest, in: Capsule())
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, 16).padding(.top, 22)
            }
            .padding(.top, 24).padding(.bottom, 20)
        }
        .background(c.surface)
        .onDisappear { if app.ui.tour == .sheet { app.ui.tour = nil } }
        .sheet(isPresented: Binding(get: { app.ui.runs.editing != nil }, set: { if !$0 { app.ui.runs.editing = nil } })) {
            // The run may be gone meanwhile (an Undo of its start): then there is nothing to edit.
            if let id = app.ui.runs.editing, let run = runs.run(id) {
                EditRunSheet(run: run).pocketSheet(c)
            }
        }
    }

    private func pick(_ view: RunView) {
        app.ui.runs.view = view
        app.ui.runs.window = nil
    }
}

private struct SheetSectionTitle: View {
    let text: String
    @Environment(\.pocket) private var c
    var body: some View {
        Text(text.uppercased(with: L10n.locale)).font(.pLabelSmall).foregroundStyle(c.textMuted)
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
    }
}

/// A row of the Runs sheet: the run's colour (a check when it's the one shown), its name, dates and
/// count, and a pencil ([onEdit], read out as [editLabel]) to rename, recolour or delete it.
private struct PickRow: View {
    let color: Color
    let title: String
    let tag: String?
    let detail: String
    let trailing: String?
    let selected: Bool
    let editLabel: String?
    let onClick: () -> Void
    let onEdit: (() -> Void)?
    @Environment(\.pocket) private var c

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onClick) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(color)
                        if selected { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(onRunColor) }
                    }
                    .frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(title).font(.pTitleMedium.weight(.bold)).foregroundStyle(c.textPrimary).lineLimit(1)
                            if let tag {
                                Text(tag).font(.pLabelSmall).foregroundStyle(c.textSecondary).lineLimit(1)
                                    .padding(.horizontal, 7).padding(.vertical, 3).background(c.surfaceHighest, in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        // Long dates (German, Hungarian) take a second line next to the pencil rather than losing the count.
                        Text(detail).font(.pBodySmall).foregroundStyle(c.textSecondary).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    if let trailing { Text(trailing).font(.pTitleSmall.weight(.bold)).foregroundStyle(c.textSecondary) }
                }
                .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "pencil").font(.system(size: 17)).foregroundStyle(c.textSecondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel(editLabel ?? "")
                .padding(.trailing, 4)
            }
        }
        .background(selected ? c.surfaceHigh : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 12)
    }
}

private struct YearChip: View {
    let year: Int
    let count: Int
    let selected: Bool
    let action: () -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(String(year)).font(.pBodyLarge.weight(.medium)).foregroundStyle(c.textPrimary)
                Text(tp("runs_year_short", count)).font(.pLabelSmall).foregroundStyle(c.textMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(selected ? c.surfaceHighest : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay { if !selected { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outline, lineWidth: 1) } }
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tp("runs_year_description", count, year))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - New run, edit run, delete run

/// Start a new run? A name (this year by default) and the run's colour (the first one no run uses;
/// colours in use are dimmed), in the app's own colours.
struct NewRunSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var name = ""
    @State var color = -1
    /// Started already (a double tap, or Return and a tap while the window closes, starts one run).
    @State var started = false

    var body: some View {
        let runs = app.runs.state
        // Named after the year it's for: in December that's the coming one.
        let now = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        let year = (now.year ?? 2026) + (now.month == 12 ? 1 : 0)
        let ending = runs.current
        let start = {
            guard !started else { return }
            started = true
            let clean = name.trimmingCharacters(in: .whitespaces)
            app.startRun(clean.isEmpty ? runs.defaultName(year) : clean, color: color < 0 ? runs.nextColor() : color)
            app.ui.runs.window = nil
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        if let ending {
                            styled(t("runs_new_body"), ["0", runTitle(ending), t("runs_title")], strong: c.textPrimary)
                        } else {
                            styled(t("runs_new_body_first"), ["0"], strong: c.textPrimary)
                        }
                    }
                    .font(.pBody).foregroundStyle(c.textSecondary).fixedSize(horizontal: false, vertical: true)
                    RunNameField(name: $name, onDone: start).padding(.top, 16)
                    Text(t("runs_colour_this")).font(.pLabelLarge).foregroundStyle(c.textSecondary).padding(.top, 16).padding(.bottom, 6)
                    Swatches(selected: color < 0 ? runs.nextColor() : color, usedBy: Dictionary(runs.runs.map { ($0.color, $0.name) }) { a, _ in a }) { color = $0 }
                    Button(action: start) {
                        Text(t("runs_start_run")).font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 48).background(c.accent, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 24)
                }
                .padding(.horizontal, 24).padding(.vertical, 8)
            }
            .background(c.surfaceHigh)
            .navigationTitle(t("runs_new_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("common_cancel")) { app.ui.runs.window = nil }.foregroundStyle(c.textSecondary) }
            }
        }
        .onAppear { if name.isEmpty { name = runs.defaultName(year) } }
        .presentationDetents([.medium, .large])
        .presentationBackground(c.surfaceHigh)
    }
}

/// The pencil on a run in the Runs sheet: its name and colour, in the app's own colours like the New
/// run window, and Delete run (not for the only run): "Delete run 2025?", then an Undo message.
struct EditRunSheet: View {
    let run: ReadingRun
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var name = ""
    @State var color = -1

    var body: some View {
        let runs = app.runs.state
        let ui = app.ui.runs
        let save = {
            // An empty name keeps the old one.
            app.runs.edit(run.id, name: name, color: color < 0 ? run.color : color)
            ui.editing = nil
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    RunNameField(name: $name, onDone: save)
                    Text(t("runs_colour_this")).font(.pLabelLarge).foregroundStyle(c.textSecondary).padding(.top, 16).padding(.bottom, 6)
                    Swatches(selected: color < 0 ? run.color : color,
                             usedBy: Dictionary(runs.runs.filter { $0.id != run.id }.map { ($0.color, $0.name) }) { a, _ in a }) { color = $0 }
                    // The only run can't be deleted.
                    if runs.runs.count > 1 {
                        Button { ui.confirmingDelete = true } label: {
                            Label(t("runs_delete"), systemImage: "trash").font(.pLabelLarge).foregroundStyle(c.error).frame(minHeight: 44)
                        }
                        .padding(.top, 12)
                    }
                    Button(action: save) {
                        Text(t("runs_save")).font(.pLabelLarge.weight(.semibold)).foregroundStyle(c.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 48).background(c.accent, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 16)
                }
                .padding(.horizontal, 24).padding(.vertical, 8)
            }
            .background(c.surfaceHigh)
            .navigationTitle(t("runs_edit_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("common_cancel")) { ui.editing = nil }.foregroundStyle(c.textSecondary) }
            }
        }
        .onAppear { if name.isEmpty { name = run.name } }
        .presentationDetents([.medium, .large])
        .presentationBackground(c.surfaceHigh)
        .alert(t("runs_delete_title", runLabel(run)), isPresented: Binding(get: { ui.confirmingDelete }, set: { ui.confirmingDelete = $0 })) {
            Button(t("runs_delete_confirm"), role: .destructive) { app.confirmDeleteRun(run) }
            Button(t("common_cancel"), role: .cancel) {}
        } message: {
            // The run current again (RunsStore.delete picks it the same way: the newest other run).
            let madeCurrent = run.isCurrent ? runs.runs.last(where: { $0.id != run.id }).map { t("runs_delete_made_current", runLabel($0)) } : nil
            Text([t("runs_delete_body"), madeCurrent].compactMap { $0 }.joined(separator: " "))
        }
    }
}

/// A run's name, in the New run and Edit run windows.
private struct RunNameField: View {
    @Binding var name: String
    let onDone: () -> Void
    @Environment(\.pocket) private var c
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t("runs_name")).font(.pLabelMedium).foregroundStyle(c.textSecondary)
            TextField(t("runs_name"), text: $name)
                .font(.pBodyLarge).foregroundStyle(c.textPrimary).tint(c.accent)
                .textInputAutocapitalization(.sentences).submitLabel(.done).onSubmit(onDone)
                .onChange(of: name) { _, new in if new.count > RunNames.maxLength { name = String(new.prefix(RunNames.maxLength)) } }
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.outline, lineWidth: 1))
        }
    }
}

/// The six run colours as a choice; colours other runs use are dimmed and named for VoiceOver.
private struct Swatches: View {
    let selected: Int
    let usedBy: [Int: String]
    let onSelect: (Int) -> Void
    @Environment(\.pocket) private var c

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<RunColors.count, id: \.self) { i in
                let chosen = i == selected
                Button { onSelect(i) } label: {
                    ZStack {
                        if chosen { Circle().stroke(c.textPrimary, lineWidth: 2).frame(width: 40, height: 40) }
                        Circle().fill(runColor(i)).frame(width: 32, height: 32).opacity(!chosen && usedBy[i] != nil ? 0.3 : 1)
                        if chosen { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(onRunColor) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(usedBy[i].map { t("runs_colour_used_by", runColourName(i), $0) } ?? runColourName(i))
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }
}

/// [template] ("%2$@ is kept.") with each %n$@ replaced by [args]' n-th text, in bold and the main text colour.
private func styled(_ template: String, _ args: [String], strong: Color) -> Text {
    var out = Text("")
    var rest = Substring(template)
    while let r = rest.range(of: "%[0-9]\\$@", options: .regularExpression) {
        out = out + Text(String(rest[..<r.lowerBound]))
        let n = Int(String(rest[r].dropFirst().prefix(1))) ?? 0
        if n >= 1 && n <= args.count {
            out = out + Text(args[n - 1]).bold().foregroundColor(strong)
        } else {
            out = out + Text(String(rest[r]))
        }
        rest = rest[r.upperBound...]
    }
    return out + Text(String(rest))
}

extension View {
    /// A sheet in the theme's colours.
    func pocketSheet(_ c: PocketPalette) -> some View {
        environment(\.pocket, c).preferredColorScheme(c.light ? .light : .dark)
    }
}

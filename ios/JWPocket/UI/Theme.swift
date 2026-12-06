import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// One colour theme, picked in Settings (or when the app first starts). Same colours as Android.
enum PocketPalette: String, CaseIterable, Identifiable {
    case charcoal, navy, tweed, oxford, linen
    var id: String { rawValue }

    var label: String { t("theme_" + rawValue) }
    var light: Bool { self == .linen }

    private var hexes: (bg: UInt32, s: UInt32, sh: UInt32, shh: UInt32, accent: UInt32, onAccent: UInt32, success: UInt32,
                        tp: UInt32, ts: UInt32, tm: UInt32, outline: UInt32, outlineV: UInt32, error: UInt32) {
        switch self {
        case .charcoal: return (0x0B0C10, 0x15171D, 0x1E2129, 0x282C36, 0xFF3D5A, 0xFFFFFF, 0x3DDC97, 0xF4F5F7, 0xA3A8B4, 0x6E7380, 0x3A3F4B, 0x262A33, 0xFF6B6B)
        case .navy: return (0x0A1020, 0x111A2E, 0x18233B, 0x223150, 0xE0AE4C, 0x1B1406, 0x5BD6A2, 0xF1F4FA, 0xA6B0C4, 0x6B7894, 0x34436A, 0x1E2A45, 0xFF7A7A)
        case .tweed: return (0x13110E, 0x1C1915, 0x26221C, 0x312B23, 0xE5824A, 0x1D0F06, 0x7FCB8A, 0xF6F0E7, 0xB7AC9C, 0x7E7465, 0x4A4134, 0x2E2820, 0xFF7B6B)
        case .oxford: return (0x0B1426, 0x0E1A31, 0x12213E, 0x1A2E54, 0x5A82C4, 0xFFFFFF, 0x5BD6A2, 0xE9EFFB, 0x9CADCB, 0x6F82A5, 0x2C4170, 0x172848, 0xFF7A7A)
        case .linen: return (0xF5F2EC, 0xECE7DE, 0xE4DED2, 0xD8D0C1, 0x24457E, 0xFFFFFF, 0x2E8B57, 0x1B1E25, 0x565C68, 0x8B909A, 0xB9B1A2, 0xD6CFC1, 0xC62828)
        }
    }

    var background: Color { Color(hex: hexes.bg) }
    var surface: Color { Color(hex: hexes.s) }
    var surfaceHigh: Color { Color(hex: hexes.sh) }
    var surfaceHighest: Color { Color(hex: hexes.shh) }
    var accent: Color { Color(hex: hexes.accent) }
    var accentSoft: Color { Color(hex: hexes.accent, alpha: 0.2) }
    var onAccent: Color { Color(hex: hexes.onAccent) }
    /// The accent over a darkened picture: a light theme's dark accent would vanish there.
    var accentOnImage: Color { light ? Color(hex: 0x9DB8EA) : accent }
    var success: Color { Color(hex: hexes.success) }
    var textPrimary: Color { Color(hex: hexes.tp) }
    var textSecondary: Color { Color(hex: hexes.ts) }
    var textMuted: Color { Color(hex: hexes.tm) }
    var outline: Color { Color(hex: hexes.outline) }
    var outlineVariant: Color { Color(hex: hexes.outlineV) }
    var error: Color { Color(hex: hexes.error) }
    /// Tab bar icons and labels that are not selected.
    var tabIdle: Color { self == .oxford ? Color(hex: 0x9DAECD) : textMuted }
    /// The selected tab's icon and label.
    var tabActive: Color { self == .oxford ? .white : accent }
    var scrim: Color { Color.black.opacity(0.8) }

    static func of(_ key: String?) -> PocketPalette { PocketPalette(rawValue: key ?? "") ?? .charcoal }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue: PocketPalette = .charcoal }

extension EnvironmentValues {
    /// The colours screens use; they follow the theme picked in Settings.
    var pocket: PocketPalette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// The Android app's type scale, on iOS text styles so Dynamic Type still works.
extension Font {
    static let pHeadline = Font.system(.title, design: .default).weight(.bold)
    static let pHeadlineSmall = Font.system(.title2).weight(.bold)
    static let pTitleLarge = Font.system(.title2).weight(.bold)
    static let pTitleMedium = Font.system(.callout).weight(.semibold)
    static let pTitleSmall = Font.system(.subheadline).weight(.semibold)
    static let pBodyLarge = Font.system(.callout)
    static let pBody = Font.system(.subheadline)
    static let pBodySmall = Font.system(.caption)
    static let pLabelLarge = Font.system(.subheadline).weight(.medium)
    static let pLabelMedium = Font.system(.caption).weight(.medium)
    static let pLabelSmall = Font.system(.caption2).weight(.semibold)
}

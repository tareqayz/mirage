import AppKit
import SwiftUI

/// The Mirage colours, Day and Night. In Figma these are the "sky/*" variables (bar) and "glass/*" variables (dropdowns).
struct Palette: Equatable {
    let isNight: Bool

    // Bar
    var ink: Color
    var inkMuted: Color
    var inkDim: Color       // workspaces you're not in
    var shadow: Color       // 1 pt below every glyph
    var glow: Color         // weather glyph, underline, the item whose dropdown is open

    // Dropdowns
    let text: Color
    let textMuted: Color
    let hover: Color
    let disc: Color
    let accent: Color       // switches, sliders, the selected disc, today
    let onAccent: Color
    var attention = Color(argb: 0xffffae85) // an agent that needs you, a low battery

    static let night = Palette(
        isNight: true,
        ink: Color(argb: 0xffe8ecf8), inkMuted: Color(argb: 0xb8e8ecf8), inkDim: Color(argb: 0x99e8ecf8),
        shadow: Color(argb: 0x8c000000), glow: Color(argb: 0xffb0c4f4),
        text: Color(argb: 0xffe8ecf8), textMuted: Color(argb: 0xbde8ecf8), hover: Color(argb: 0x1affffff),
        disc: Color(argb: 0x1fffffff), accent: Color(argb: 0xffb0c4f4), onAccent: Color(argb: 0xff0b1330))

    static let day = Palette(
        isNight: false,
        ink: Color(argb: 0xffffffff), inkMuted: Color(argb: 0xb8ffffff), inkDim: Color(argb: 0x99ffffff),
        shadow: Color(argb: 0x8014285a), glow: Color(argb: 0xffface82),
        text: Color(argb: 0xffffffff), textMuted: Color(argb: 0xdbffffff), hover: Color(argb: 0x33ffffff),
        disc: Color(argb: 0x3dffffff), accent: Color(argb: 0xffface82), onAccent: Color(argb: 0xff4a2e0a))
}

extension Palette {
    /// The same colours for a pale sky, where white would disappear: navy text and a deeper accent.
    var onLightSky: Palette {
        var palette = self
        palette.ink = Color(argb: 0xff14214a)
        palette.inkMuted = Color(argb: 0xc714214a)
        palette.inkDim = Color(argb: 0x9414214a)
        palette.shadow = Color(argb: 0x47ffffff)
        palette.glow = isNight ? Color(argb: 0xff3553b8) : Color(argb: 0xff9a5600)
        palette.attention = Color(argb: 0xffc2410c)
        return palette
    }
}

extension Color {
    /// 0xAARRGGBB
    init(argb: UInt32) {
        func channel(_ shift: UInt32) -> Double { Double((argb >> shift) & 0xff) / 255 }
        self.init(.sRGB, red: channel(16), green: channel(8), blue: channel(0), opacity: channel(24))
    }
}

/// The colours to draw with. Day or Night follows the macOS appearance. Light or dark text follows the wallpaper, which can
/// be bright in Dark Mode too.
///
/// macOS makes the same choice for its own menu bar. A status item shows the result, without needing any permission, so
/// Mirage keeps one that is 0 pt wide.
@Observable final class Theme {
    private(set) var palette = Palette.night
    /// For testing: overrides what the wallpaper asks for.
    @ObservationIgnored var forcedLightSky: Bool? { didSet { update() } }
    @ObservationIgnored private let statusItem = NSStatusBar.system.statusItem(withLength: 0)
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init() {
        observations = [
            NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
            statusItem.button?.window?.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } },
        ].compactMap(\.self)
        update()
    }

    func update() {
        let isNight = Self.isDark(NSApp.effectiveAppearance)
        let isLightSky = forcedLightSky ?? statusItem.button?.window.map { !Self.isDark($0.effectiveAppearance) } ?? false
        let base = isNight ? Palette.night : .day
        let next = isLightSky ? base.onLightSky : base
        if next != palette { palette = next }
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        [.darkAqua, .vibrantDark].contains(appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark]))
    }
}

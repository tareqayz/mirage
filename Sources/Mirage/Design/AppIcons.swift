import AppKit

/// The bar's icon for an app. First choice is its glyph in sketchybar-app-font, looked up in the font's own name list
/// (`Support/icon_map.json`, `make icons` updates it). Apps that aren't in there get an SF Symbol: a fitting one from
/// `symbols`, or else the app's first letter in a small tile.
enum AppIcons {
    enum Icon: Equatable {
        /// Written as a ligature, such as ":safari:".
        case glyph(String)
        case symbol(String)
    }

    nonisolated static let font = "sketchybar-app-font"

    /// Names the font's list doesn't have.
    private static let extraGlyphs = [
        "Visual Studio Code": ":code:",
        "Grok": ":grok_bot:",
        "BambuStudio": ":bambu_studio:",
        "keymapp": ":keymapp:",
    ]

    private static let symbols = [
        "Zwift": "bicycle",
        "CapCut": "scissors",
        "iMovie": "film.fill",
        "DJI Studio": "video.fill",
        "SketchUp": "cube.fill",
        "LayOut": "pencil.and.ruler.fill",
        "Connect IQ SDK Manager": "applewatch",
        "SdkManager": "applewatch",
        "Pass Designer": "wallet.pass.fill",
        "GPG Keychain": "key.fill",
        "HP": "printer.fill",
        "Developer": "hammer.fill",
        "Photo Booth": "camera.fill",
        "Image Capture": "camera.fill",
        "Screen Sharing": "display.2",
    ]

    private static let map = Bundle.main.url(forResource: "icon_map", withExtension: "json").flatMap { IconMap($0) }
    private static var known: [String: Icon] = [:]

    static func icon(for app: String) -> Icon {
        if let icon = known[app] { return icon }
        let icon = icon(for: app, in: map)
        known[app] = icon
        return icon
    }

    static func icon(for app: String, in map: IconMap?) -> Icon {
        if let glyph = extraGlyphs[app] ?? map?.glyph(for: app), isInFont(glyph) { return .glyph(glyph) }
        if let symbol = symbols[app], isSymbol(symbol) { return .symbol(symbol) }
        if let first = app.first(where: { $0.isLetter || $0.isNumber }) {
            let tile = "\(first.lowercased()).square.fill"
            if isSymbol(tile) { return .symbol(tile) }
        }
        return .symbol("app.fill")
    }

    /// The installed font can be older than the list. It would then draw the ligature's name as text.
    static func isInFont(_ glyph: String) -> Bool {
        guard let font = NSFont(name: font, size: 14) else { return false }
        return CTLineGetGlyphCount(CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: [.font: font]))) == 1
    }

    private static func isSymbol(_ name: String) -> Bool { NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil }
}

/// sketchybar-app-font's list of app names and their glyphs. A name can end in "*", which stands for any ending.
struct IconMap {
    private struct Entry: Decodable {
        let iconName: String
        let appNames: [String]
    }

    private var exact: [String: String] = [:]
    private var beginnings: [(String, String)] = []

    init?(_ url: URL) {
        guard let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return nil }
        for entry in entries {
            for name in entry.appNames {
                if name.hasSuffix("*") { beginnings.append((String(name.dropLast()), entry.iconName)) } else { exact[name] = entry.iconName }
            }
        }
    }

    func glyph(for app: String) -> String? { exact[app] ?? beginnings.first { app.hasPrefix($0.0) }?.1 }
}

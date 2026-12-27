import AppKit
import Testing
@testable import Mirage

private let map = IconMap(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Support/icon_map.json").standardizedFileURL)

@Test func readsTheFontsNameList() throws {
    let map = try #require(map)
    #expect(map.glyph(for: "Telegram") == ":telegram:")
    #expect(map.glyph(for: "Adobe Photoshop 2026") != nil)
    #expect(map.glyph(for: "Zwift") == nil)
}

@Test func appsWithoutAGlyphGetASymbolOrTheirLetter() {
    #expect(AppIcons.icon(for: "Zwift", in: map) == .symbol("bicycle"))
    #expect(AppIcons.icon(for: "Framer", in: map) == .symbol("f.square.fill"))
    #expect(AppIcons.icon(for: "1Blocker", in: nil) == .symbol("1.square.fill"))
    #expect(AppIcons.icon(for: "", in: nil) == .symbol("app.fill"))
}

@Test(.enabled(if: NSFont(name: AppIcons.font, size: 14) != nil)) func noticesGlyphsMissingFromTheInstalledFont() {
    #expect(AppIcons.isInFont(":safari:"))
    #expect(!AppIcons.isInFont(":no_such_app:"))
    #expect(AppIcons.icon(for: "Safari", in: map) == .glyph(":safari:"))
}

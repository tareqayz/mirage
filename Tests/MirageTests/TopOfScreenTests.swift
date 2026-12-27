import CoreGraphics
import Testing
@testable import Mirage

// Window list entries as macOS 27.3 reports them on a 1512 × 982 display with a notch.
private let laptop: CGDirectDisplayID = 1
private let external: CGDirectDisplayID = 2
private let displays: [CGDirectDisplayID: CGRect] = [
    laptop: CGRect(x: 0, y: 0, width: 1512, height: 982), external: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
]

private func window(_ owner: String, level: Int, y: CGFloat = 0, height: CGFloat = 33) -> [String: Any] {
    [kCGWindowOwnerName as String: owner, kCGWindowLayer as String: level,
     kCGWindowBounds as String: CGRect(x: 0, y: y, width: 1512, height: height).dictionaryRepresentation]
}
private let strip = window("MenuBarAgent", level: 25)
private let bar = window("Mirage", level: 3, height: 32)
private func menuBar(y: CGFloat) -> [String: Any] { window("Window Server", level: 24, y: y) }

private func raises(_ windows: [[String: Any]]) -> Bool {
    let top = TopOfScreen(windows: windows, displays: displays)
    #expect(!top.raisesBar(on: external))
    return top.raisesBar(on: laptop)
}

@Test func barGoesAboveTheStripWhileTheMenuBarIsHidden() {
    #expect(raises([strip, bar]))
    #expect(raises([strip, menuBar(y: -33), bar]))
}

@Test func barStaysBelowTheMenuBarWhileItShowsOrSlides() {
    #expect(!raises([menuBar(y: 0), bar]))
    #expect(!raises([menuBar(y: -20), strip, bar]))
    #expect(!raises([bar]))
}

@Test func windowsThatCoverTheWholeDisplayAreNotTheStrip() {
    #expect(!raises([window("MenuBarAgent", level: 25, height: 982), bar]))
    #expect(raises([strip, window("screencaptureui", level: 24, height: 982)]))
}

@Test func looksCloselyFromTheMomentTheMenuBarComesDown() {
    var levels = BarLevels()
    let hidden = TopOfScreen(windows: [strip], displays: displays), shown = TopOfScreen(windows: [menuBar(y: 0)], displays: displays)
    levels.update(hidden, displays: [laptop], at: 0)
    #expect(levels.raised == [laptop] && !levels.looksClosely(at: 0))
    levels.update(shown, displays: [laptop], at: 5)
    #expect(levels.raised.isEmpty && levels.looksClosely(at: 5))
    levels.update(shown, displays: [laptop], at: 16)
    #expect(!levels.looksClosely(at: 16))
    levels.update(hidden, displays: [laptop], at: 17)
    #expect(levels.raised == [laptop] && !levels.looksClosely(at: 17))
}

@Test func looksCloselyAfterLeavingAFullScreenSpaceUntilTheStripIsBack() {
    var levels = BarLevels()
    levels.expectChange(at: 100)
    levels.update(TopOfScreen(windows: [bar], displays: displays), displays: [laptop], at: 100)
    #expect(levels.raised.isEmpty && levels.looksClosely(at: 100.6))
    levels.update(TopOfScreen(windows: [strip, bar], displays: displays), displays: [laptop], at: 100.6)
    #expect(levels.raised == [laptop])
    #expect(!levels.looksClosely(at: 104))
}

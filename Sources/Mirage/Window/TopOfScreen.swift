// Adapted from StableBar (https://github.com/stablebox/StableBar): MenuBarStrip.swift and MenuBarStripLevels.swift.
// MIT License, Copyright (c) 2026 Sebastien Graf and Steve Mendes Reis. Full notice in Support/StableBar-LICENSE.

import CoreGraphics
import Foundation

/// What covers the top of each display, read from macOS's public window list.
///
/// On macOS 27, while the menu bar hides itself on a display with a notch, a system process called MenuBarAgent keeps
/// an invisible strip over the menu bar's area. A click on the strip shows the menu bar and never reaches a bar
/// underneath. The strip goes away while the menu bar shows.
nonisolated struct TopOfScreen: Equatable {
    /// Points below the top edge where macOS starts to bring the menu bar down.
    static let revealBand: CGFloat = 5

    private(set) var strips: Set<CGDirectDisplayID> = []
    /// Displays whose menu bar shows, or is sliding in or out.
    private(set) var menuBars: Set<CGDirectDisplayID> = []

    init(windows: [[String: Any]], displays: [CGDirectDisplayID: CGRect]) {
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let menuBarLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        for window in windows {
            guard let level = window[kCGWindowLayer as String] as? Int, level == menuBarLevel || level >= statusLevel,
                  let dictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary)
            else { continue }
            for (id, display) in displays {
                // Other apps put windows at these levels too, such as the screenshot tool, which covers the display.
                let coversTop = bounds.minX <= display.minX + 1 && bounds.maxX >= display.maxX - 1
                    && bounds.minY <= display.minY + 1 && bounds.height < display.height / 4
                guard coversTop else { continue }
                if level == menuBarLevel, bounds.maxY > display.minY + 1 {
                    menuBars.insert(id)
                }
                if level >= statusLevel, bounds.minY >= display.minY - 1,
                   window[kCGWindowOwnerName as String] as? String == "MenuBarAgent" {
                    strips.insert(id)
                }
            }
        }
    }

    /// Whether the bar has to go above the strip. While the menu bar shows, the bar stays below it.
    func raisesBar(on display: CGDirectDisplayID) -> Bool {
        strips.contains(display) && !menuBars.contains(display)
    }

    static func isAtTop(_ pointer: CGPoint, of display: CGRect) -> Bool {
        display.minX <= pointer.x && pointer.x < display.maxX
            && display.minY <= pointer.y && pointer.y <= display.minY + revealBand
    }
}

/// Which bars are above the strip, and whether to look closely because that is about to change.
nonisolated struct BarLevels: Equatable {
    /// How long to look closely after the menu bar came down, so that the bar is back as soon as it goes.
    static let menuBarTime: TimeInterval = 10
    /// How long to look closely after switching Spaces. The strip comes back once the new Space has slid in.
    static let spaceTime: TimeInterval = 3

    private(set) var raised: Set<CGDirectDisplayID> = []
    private var loweredAt: [CGDirectDisplayID: TimeInterval] = [:]
    private var expectedUntil: TimeInterval = 0

    func looksClosely(at now: TimeInterval) -> Bool { !loweredAt.isEmpty || now < expectedUntil }

    /// Call when a Space, a display or the lock screen changes: the strip may come or go within a few moments.
    mutating func expectChange(at now: TimeInterval) { expectedUntil = now + Self.spaceTime }

    mutating func update(_ top: TopOfScreen, displays: Set<CGDirectDisplayID>, at now: TimeInterval) {
        let before = raised
        raised = displays.filter(top.raisesBar(on:))
        for id in before.subtracting(raised) { loweredAt[id] = now }
        loweredAt = loweredAt.filter { displays.contains($0.key) && !raised.contains($0.key) && now - $0.value < Self.menuBarTime }
    }
}

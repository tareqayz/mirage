import AppKit
import SwiftUI

/// The window the glass card lives in: as wide as the display, below the bar, and transparent, so that the card can glide
/// from item to item. Clicks beside the card fall through to your apps. It takes the keyboard while a dropdown is open (for
/// Esc and the arrow keys) without making Mirage the active app, like Spotlight.
final class DropdownPanel: NSPanel {
    /// Returns whether the key was used.
    var onKey: ((NSEvent) -> Bool)?

    init(_ content: some View) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]
        // White text on dark glass, by day as well as by night.
        appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }
}

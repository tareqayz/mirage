import AppKit
import SwiftUI

/// The transparent window around the notch. Clicks go through it everywhere but on the island's shape. Unlike the bar, it
/// may appear over full-screen apps.
final class IslandPanel: NSPanel {
    nonisolated static let size = CGSize(width: 440, height: 420)

    init(screen: NSScreen, midX: CGFloat) {
        let frame = NSRect(x: midX - Self.size.width / 2, y: screen.frame.maxY - Self.size.height, width: Self.size.width, height: Self.size.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Above the bar, MenuBarAgent's strip and the menu bar
        level = NSWindow.Level(rawValue: NSWindow.Level.aboveStrip.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Holds the drawn island and handles the mouse for it, for the same reason as `BarContentView`.
final class IslandContentView: NSView {
    /// Where the pointer is, measured from the middle of the top edge, or nil outside the window.
    var onPointer: ((CGPoint?) -> Void)?
    var onPress: ((CGPoint) -> Void)?
    var isOnIsland: ((CGPoint) -> Bool)?

    init(_ host: NSView) {
        super.init(frame: NSRect(origin: .zero, size: IslandPanel.size))
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func point(_ location: NSPoint) -> CGPoint { CGPoint(x: location.x - bounds.midX, y: bounds.maxY - location.y) }

    override func hitTest(_ point: NSPoint) -> NSView? { isOnIsland?(self.point(convert(point, from: superview))) == true ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onPress?(point(convert(event.locationInWindow, from: nil))) }
    override func mouseMoved(with event: NSEvent) { onPointer?(point(convert(event.locationInWindow, from: nil))) }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { onPointer?(nil) }
}

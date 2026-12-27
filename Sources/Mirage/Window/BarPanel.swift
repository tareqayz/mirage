import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// The transparent bar across the top of one display. It never becomes the active window, so using it doesn't take the
/// focus from the app you're in.
final class BarPanel: NSPanel {
    static let height: CGFloat = 32

    init(screen: NSScreen) {
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - Self.height, width: screen.frame.width, height: Self.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .floating
        // On every Space and out of Mission Control's way, but not over full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        // Set explicitly, so that clicks between the glyphs count too. Otherwise macOS lets them fall through the
        // transparent parts of a window.
        ignoresMouseEvents = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // macOS moves windows out of the menu bar's area; this one belongs there.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Holds the drawn bar and handles the mouse for it. SwiftUI would ignore the first click, because Mirage is never the
/// active app.
final class BarContentView: NSView {
    private let geometry: BarGeometry
    private var hovered: BarItem?
    var onPress: ((BarItem?) -> Void)?
    var onHover: ((BarItem?) -> Void)?
    /// Called with the change in volume, 0…1.
    var onScroll: ((BarItem?, Double) -> Void)?

    init(_ host: NSView, geometry: BarGeometry) {
        self.geometry = geometry
        super.init(frame: .zero)
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func item(at event: NSEvent) -> BarItem? { geometry.item(at: convert(event.locationInWindow, from: nil).x) }

    override func mouseDown(with event: NSEvent) { onPress?(item(at: event)) }
    override func rightMouseDown(with event: NSEvent) { onPress?(item(at: event)) }
    override func mouseMoved(with event: NSEvent) { hover(item(at: event)) }
    override func mouseEntered(with event: NSEvent) { hover(item(at: event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }

    private func hover(_ item: BarItem?) {
        guard item != hovered else { return }
        hovered = item
        onHover?(item)
    }

    override func scrollWheel(with event: NSEvent) {
        // Fingers up is louder, whether or not natural scrolling is on.
        let direction: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 0.002 : 0.02
        onScroll?(item(at: event), event.scrollingDeltaY * direction * step)
    }
}

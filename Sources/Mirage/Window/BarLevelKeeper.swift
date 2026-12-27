import AppKit
import os

extension NSWindow.Level {
    /// Just above MenuBarAgent's strip, which sits at the status window level.
    static let aboveStrip = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
}

/// Keeps each bar above MenuBarAgent's strip while the menu bar is hidden, so that clicks reach the bar, and below the
/// menu bar while macOS shows it.
final class BarLevelKeeper: NSResponder {
    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var levels = BarLevels()
    private var timer: Timer?
    private var interval: TimeInterval = 0
    private var lastRead: TimeInterval = 0
    private var windows: Set<Int> = []
    /// To read it: log show --last 5m --predicate 'subsystem == "local.mirage.bar"'
    private let log = Logger(subsystem: "local.mirage.bar", category: "level")
    /// Called when a window opened or closed anywhere. AeroSpace doesn't report closed windows.
    var onWindowsChange: (() -> Void)?
    /// Called with every window list that was read, at least every two seconds.
    var onRead: (([[String: Any]]) -> Void)?

    override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(stripMayChange), name: name, object: nil)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func watch(_ panels: [CGDirectDisplayID: NSPanel]) {
        for (id, panel) in panels where self.panels[id] !== panel {
            panel.contentView?.addTrackingArea(NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        self.panels = panels
        stripMayChange()
    }

    @objc private func stripMayChange() {
        log.notice("the strip may change")
        levels.expectChange(at: ProcessInfo.processInfo.systemUptime)
        read()
    }

    override func mouseEntered(with event: NSEvent) { read() }

    /// Reading the window list takes a millisecond or two. It happens every two seconds, and 30 times a second only while
    /// the strip is about to change or the pointer is at the top edge, where the menu bar may come down.
    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        if levels.looksClosely(at: now) || pointerIsAtTop || now - lastRead >= 2 { read() } else { schedule() }
    }

    private func read() {
        let now = ProcessInfo.processInfo.systemUptime
        lastRead = now
        let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let displays = panels.keys.reduce(into: [:]) { $0[$1] = CGDisplayBounds($1) }
        levels.update(TopOfScreen(windows: list, displays: displays), displays: Set(panels.keys), at: now)
        for (id, panel) in panels {
            let level: NSWindow.Level = levels.raised.contains(id) ? .aboveStrip : .floating
            if panel.level != level {
                panel.level = level
                log.notice("bar \(level == .aboveStrip ? "above the strip, clickable" : "below the menu bar", privacy: .public)")
            }
        }
        let appWindows = Set(list.compactMap { $0[kCGWindowLayer as String] as? Int == 0 ? $0[kCGWindowNumber as String] as? Int : nil })
        if appWindows != windows {
            windows = appWindows
            onWindowsChange?()
        }
        onRead?(list)
        schedule()
    }

    private func schedule() {
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let isOverBar = panels.contains { id, panel in
            let display = CGDisplayBounds(id)
            return CGRect(x: display.minX, y: display.minY, width: display.width, height: panel.frame.height).contains(pointer)
        }
        let isClose = isOverBar || levels.looksClosely(at: ProcessInfo.processInfo.systemUptime)
        let wanted = isClose ? 1.0 / 30 : 2
        guard wanted != interval || timer == nil else { return }
        interval = wanted
        timer?.invalidate()
        let timer = Timer(timeInterval: wanted, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = wanted / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private var pointerIsAtTop: Bool {
        let pointer = CGEvent(source: nil)?.location ?? .zero
        return levels.raised.contains { TopOfScreen.isAtTop(pointer, of: CGDisplayBounds($0)) }
    }
}

import AppKit

/// The system menu behind the Apple logo: a real macOS menu.
enum AppleMenu {
    static func show(in bar: NSView) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = [
            item("About This Mac", "laptopcomputer") { Settings.open("com.apple.SystemProfiler.AboutExtension") },
            item("System Settings…", "gearshape") { NSWorkspace.shared.open(URL(filePath: "/System/Applications/System Settings.app")) },
            .separator(),
            item("Lock Screen", "lock") { Task { await Shell.run("/usr/bin/pmset", ["displaysleepnow"]) } },
            item("Sleep", "moon.zzz") { Task { await Shell.run("/usr/bin/pmset", ["sleepnow"]) } },
            item("Restart…", "arrow.clockwise") { askLoginWindow("aevtrrst") },
            item("Shut Down…", "power") { askLoginWindow("aevtrsdn") },
        ]
        menu.popUp(positioning: nil, at: NSPoint(x: 8, y: -4), in: bar)
    }

    /// Opens the Mac's own Restart or Shut Down dialog. The first time, macOS asks whether Mirage may control loginwindow.
    private static func askLoginWindow(_ event: String) {
        Task { await Shell.run("/usr/bin/osascript", ["-e", "tell application \"loginwindow\" to «event \(event)»"], timeout: 120) }
    }

    private static func item(_ title: String, _ symbol: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let action = Action(run)
        let item = NSMenuItem(title: title, action: #selector(Action.choose), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.target = action
        item.representedObject = action // keeps it alive; the target alone is a weak reference
        return item
    }

    private final class Action: NSObject {
        private let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
        @objc func choose() { run() }
    }
}

enum Settings {
    /// Opens a pane of System Settings.
    static func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }
}

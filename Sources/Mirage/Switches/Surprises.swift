import AppKit
import Observation

/// Notices when you end up in another workspace without having asked for it. AeroSpace follows whichever window gets the
/// focus, also when an app takes it by itself or an agent opens something.
///
/// If nothing you did explains a switch (see `Intent`), the bar names the app and offers the way back, and a line goes to
/// ~/Library/Logs/Mirage/switches.log. Nothing happens by itself: macOS doesn't tell an agent's key presses from yours, so
/// taking the focus back could put the agent's next click into your window.
@Observable final class Surprises {
    struct Surprise: Equatable {
        let app: String
        let from: String
        let to: String
    }

    private(set) var current: Surprise?
    @ObservationIgnored private var intent = Intent()
    @ObservationIgnored private var focused = ""
    @ObservationIgnored private var frontApp = NSWorkspace.shared.frontmostApplication
    @ObservationIgnored private let startedAt = ProcessInfo.processInfo.systemUptime

    init() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated { self?.click(event) }
        }
        // Clicks on the bar and in the dropdowns
        NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated { self?.click(event) }
            return event
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(willLaunch), name: NSWorkspace.willLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(didActivate), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(didQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    func handle(_ event: AeroSpace.Event) {
        switch event {
        case .shortcut: intent.shortcut = ProcessInfo.processInfo.systemUptime
        case .workspace(let name, let previous):
            current = nil
            focused = name
            if let previous, previous != name { check(from: previous, to: name) }
        default: break
        }
    }

    func goBack() {
        guard let current else { return }
        self.current = nil
        intent.shortcut = ProcessInfo.processInfo.systemUptime
        AeroSpace.go(to: current.from)
    }

    /// Looks for a launcher in a window list.
    func look(at windows: [[String: Any]]) {
        if Self.showsLauncher(windows) { intent.launcher = ProcessInfo.processInfo.systemUptime }
    }

    private func check(from: String, to: String) {
        let time = ProcessInfo.processInfo.systemUptime
        // When you log in, apps open by themselves.
        guard time > startedAt + 30 else { return }
        look(at: CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [])
        Task {
            await readModifiers()
            guard let app = NSWorkspace.shared.frontmostApplication, !intent.explains(app.bundleIdentifier, at: time) else { return }
            let surprise = Surprise(app: app.localizedName ?? "Another app", from: from, to: to)
            let intent = intent
            Task { await SwitchLog.write(surprise, at: Date() - (ProcessInfo.processInfo.systemUptime - time), intent, time) }
            guard focused == to else { return }
            current = surprise
            try? await Task.sleep(for: .seconds(8))
            if current == surprise { current = nil }
        }
    }

    /// macOS only says when a modifier key was last used, and says it up to half a second late.
    private func readModifiers() async {
        try? await Task.sleep(for: .milliseconds(600))
        intent.modifier = ProcessInfo.processInfo.systemUptime
            - CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .flagsChanged)
    }

    private func click(_ event: NSEvent) {
        // The process that sent the click; 0 is the hardware.
        guard event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) == 0 else { return }
        intent.click = ProcessInfo.processInfo.systemUptime
    }

    @objc private func willLaunch(_ note: Notification) {
        guard let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier else { return }
        let time = ProcessInfo.processInfo.systemUptime
        Task {
            await readModifiers()
            if intent.explains(nil, at: time) { intent.launches[id] = time }
        }
    }

    @objc private func didActivate(_ note: Notification) {
        frontApp = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }

    @objc private func didQuit(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app == frontApp { intent.quit = ProcessInfo.processInfo.systemUptime }
    }

    /// Whether a search field like Spotlight's is on screen.
    nonisolated static func showsLauncher(_ windows: [[String: Any]]) -> Bool {
        windows.contains { window in
            guard let owner = window[kCGWindowOwnerName as String] as? String, ["Spotlight", "Siri", "Raycast"].contains(owner),
                  let bounds = window[kCGWindowBounds as String] as? [String: Any], let width = bounds["Width"] as? Double else { return false }
            return width >= 400 && (window[kCGWindowAlpha as String] as? Double ?? 0) > 0
        }
    }
}

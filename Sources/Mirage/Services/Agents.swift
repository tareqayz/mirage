import AppKit
import Observation

/// The AI agents on this Mac: sessions of the ones that write down what they're doing, and the apps of the others.
@Observable final class Agents {
    nonisolated struct Session: Identifiable, Equatable, Sendable {
        enum State: Int, Sendable { case needsYou, working, idle }
        let id: String
        /// As in `AppIcons`
        let icon: String
        let product: String
        let title: String
        let state: State
        /// What it's waiting for
        var reason: String?
        let since: Date
        /// The process, if it runs in a terminal
        var pid: Int32?
        /// Otherwise the app it belongs to
        var app: String?
    }

    struct App: Identifiable, Equatable {
        let id: String
        let name: String
        let url: URL
        let isRunning: Bool
    }

    private(set) var sessions: [Session] = []
    private(set) var apps: [App] = []
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var changes: FileChanges?
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var refreshing: Task<Void, Never>?

    /// Apps that don't say what they're doing. Mirage can only show whether they're open.
    private static let known = [
        ("com.anthropic.claudefordesktop", "Claude"), ("com.openai.codex", "ChatGPT"), ("com.openai.chat", "ChatGPT Classic"),
        ("com.google.GeminiMacOS", "Gemini"), ("ai.perplexity.macv3", "Perplexity"), ("com.anysphere.sand", "Grok Bot"),
        ("com.nousresearch.hermes", "Hermes"), ("com.todesktop.230313mzl4w4u92", "Cursor"), ("com.meta.endo", "Muse"),
        ("dev.agent-orchestrator.desktop", "Agent Orchestrator"), ("com.microsoft.m365copilot", "Microsoft 365 Copilot"),
    ]

    init() {
        changes = FileChanges(AgentFiles.folders) { [weak self] in self?.refresh() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.readApps() } }
        }
        readApps()
        refresh()
    }

    var active: Int { sessions.count { $0.state != .idle } }
    var needsYou: Bool { sessions.contains { $0.state == .needsYou } }

    /// Reads the files in the background, one reading at a time.
    func refresh() {
        isStale = true
        guard refreshing == nil else { return }
        refreshing = Task {
            while isStale {
                isStale = false
                let next = await Task.detached(priority: .utility) { AgentFiles.sessions() }.value
                if next != sessions {
                    sessions = next
                    onChange?()
                }
            }
            refreshing = nil
        }
    }

    private func readApps() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let next = Self.known.compactMap { id, name in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { App(id: id, name: name, url: $0, isRunning: running.contains(id)) }
        }
        apps = next.filter(\.isRunning) + next.filter { !$0.isRunning }
    }

    func open(_ app: App) { NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) }

    /// Brings the session's window to the front.
    func open(_ session: Session) {
        if let id = session.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return
        }
        guard let pid = session.pid else { return }
        var parent = pid, app: NSRunningApplication?
        while app == nil, let next = AgentFiles.process(parent)?.parent, next > 1 {
            parent = next
            app = NSRunningApplication(processIdentifier: next).flatMap { $0.activationPolicy == .regular ? $0 : nil }
        }
        guard let app else { return }
        app.activate()
        guard app.bundleIdentifier == "com.googlecode.iterm2", let tty = AgentFiles.process(pid)?.tty else { return }
        // Selects the tab too. The first time, macOS asks whether Mirage may control iTerm.
        let script = """
        on run argv
          tell application id "com.googlecode.iterm2"
            repeat with w in windows
              repeat with t in tabs of w
                repeat with s in sessions of t
                  if tty of s is item 1 of argv then
                    select w
                    select t
                    select s
                    return
                  end if
                end repeat
              end repeat
            end repeat
          end tell
        end run
        """
        Task { await Shell.run("/usr/bin/osascript", ["-e", script, tty], timeout: 120) }
    }
}

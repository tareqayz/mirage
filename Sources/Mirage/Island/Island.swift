import AppKit
import SwiftUI

/// The notch: it widens for something live and opens into a panel when you point at it or click it.
@Observable final class Island {
    enum Mode: Equatable {
        case resting
        case live(IslandState.Live)
        /// Over a full-screen app
        case alert(Agents.Session)
        case open
    }

    enum Target: Hashable {
        case session(String)
        case previous, playPause, next
    }

    /// The display with the notch, and how far the bar's items are from it.
    struct Place {
        let screen: NSScreen
        let gaps: () -> (left: CGFloat, right: CGFloat)
        let isFullScreen: () -> Bool
    }

    private(set) var mode = Mode.resting
    private(set) var notch = CGSize(width: 185, height: 32)
    private(set) var wing: CGFloat = 0
    private(set) var menuBarShows = false
    private(set) var isFullScreen = false
    private(set) var sessions: [Agents.Session] = []
    private(set) var track: NowPlaying.Track?
    var cover: NSImage? { demo == nil ? player.cover : nil }
    /// The row or button under the pointer
    private(set) var pointed: Target?

    /// Set by the view.
    @ObservationIgnored var targets: [Target: CGRect] = [:]
    /// Called before the island opens.
    @ObservationIgnored var onOpen: (() -> Void)?
    @ObservationIgnored private var state = IslandState()
    @ObservationIgnored private var place: Place?
    @ObservationIgnored private var panel: IslandPanel?
    @ObservationIgnored private var agents: Agents!
    @ObservationIgnored private var player: NowPlaying!
    @ObservationIgnored private var demo: Demo?
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var isInside = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?

    func start(_ model: Model) {
        (agents, player) = (model.agents, model.nowPlaying)
        agents.onChange = { [weak self] in self?.refresh() }
        player.onChange = { [weak self] in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    /// Puts the island on a display, or removes it with nil.
    func move(to place: Place?, _ model: Model) {
        panel?.orderOut(nil)
        (panel, self.place, isOpen, isInside) = (nil, place, false, false)
        guard let place, let left = place.screen.auxiliaryTopLeftArea, let right = place.screen.auxiliaryTopRightArea else { return }
        notch = CGSize(width: right.minX - left.maxX, height: place.screen.safeAreaInsets.top)
        let host = NSHostingView(rootView: IslandView().environment(model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        let content = IslandContentView(host)
        content.isOnIsland = { [weak self] in self?.shape.contains($0) ?? false }
        content.onPointer = { [weak self] in self?.point(at: $0) }
        content.onPress = { [weak self] in self?.press(at: $0) }
        let panel = IslandPanel(screen: place.screen, midX: (left.maxX + right.minX) / 2)
        panel.contentView = content
        panel.orderFrontRegardless()
        self.panel = panel
        refresh()
    }

    /// Reads everything anew. Called when agents, music or the windows at the top of the screen change.
    func refresh(menuBars: Set<CGDirectDisplayID>? = nil) {
        guard let place else { return }
        let now = Date()
        state.update(demo?.sessions ?? agents.sessions, at: now)
        let track = demo.map(\.track) ?? player.track
        state.update(isPlaying: track?.isPlaying ?? false, hasTrack: track != nil, at: now)
        let isFullScreen = demo?.isFullScreen ?? place.isFullScreen()
        let gaps = place.gaps()
        let wing = isFullScreen ? IslandShape.wing : IslandShape.wing(leftGap: gaps.left, rightGap: gaps.right)
        let menuBarShows = menuBars.map { $0.contains(place.screen.displayID) } ?? self.menuBarShows
        let sessions = Array((demo?.sessions ?? agents.sessions).filter { $0.state != .idle }.prefix(4))
        if isFullScreen || (sessions.isEmpty && track == nil) { isOpen = false }

        var mode = Mode.resting
        if isFullScreen {
            if let session = state.alert(at: now) {
                mode = .alert(session)
            } else if case .alert(let session) = self.mode, isInside, sessions.contains(where: { $0.id == session.id && $0.state == .needsYou }) {
                mode = self.mode // it stays while you point at it
            }
        } else if isOpen {
            mode = .open
        } else if let live = state.live(at: now), wing > 0, !menuBarShows {
            mode = .live(live)
        }
        if (mode, wing, menuBarShows, isFullScreen, sessions, track) != (self.mode, self.wing, self.menuBarShows, self.isFullScreen, self.sessions, self.track) {
            withAnimation(Self.motion) {
                (self.mode, self.wing, self.menuBarShows) = (mode, wing, menuBarShows)
                (self.isFullScreen, self.sessions, self.track) = (isFullScreen, sessions, track)
            }
        }
        timer?.invalidate()
        guard let next = state.nextChange(after: now) else { return }
        let timer = Timer(fire: next + 0.05, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static var motion: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.38, bounce: 0.18)
    }

    var shape: IslandShape {
        let top = CGSize(width: notch.width + 2 * wing, height: notch.height)
        switch mode {
        case .resting: return IslandShape(top: notch, radius: 10)
        case .live: return IslandShape(top: top)
        case .alert:
            return IslandShape(top: notch, body: CGSize(width: IslandShape.alertWidth, height: notch.height + 52), radius: 26)
        case .open:
            let height = IslandShape.openHeight(notch: notch.height, sessions: sessions.count, hasTrack: track != nil)
            let body = CGSize(width: IslandShape.openWidth, height: height)
            // While the menu bar shows, only the part below it is wide, so that no menu gets covered.
            return IslandShape(top: menuBarShows ? notch : CGSize(width: body.width, height: notch.height), body: body, radius: 30)
        }
    }

    // MARK: Mouse

    private func point(at point: CGPoint?) {
        let isInside = point.map(shape.contains) ?? false
        let pointed = point.flatMap { point in targets.first { $0.value.contains(point) }?.key }
        if pointed != self.pointed { self.pointed = isInside ? pointed : nil }
        guard isInside != self.isInside else { return }
        self.isInside = isInside
        pending?.cancel()
        // A pointer that only passes by doesn't open it, and slipping off for a moment doesn't close it.
        pending = Task {
            try? await Task.sleep(for: .milliseconds(isInside ? 250 : 350))
            guard !Task.isCancelled else { return }
            if isInside { open() } else { close() }
        }
    }

    private func press(at point: CGPoint) {
        pending?.cancel()
        guard let target = targets.first(where: { $0.value.contains(point) })?.key, mode != .resting else { return open() }
        switch target {
        case .session(let id):
            let session = sessions.first { $0.id == id }
            close()
            if let session, demo == nil { agents.open(session) }
        case .previous: send(.previous)
        case .playPause: send(.playPause)
        case .next: send(.next)
        }
    }

    private func send(_ command: NowPlaying.Command) { if demo == nil { player.send(command) } }

    private func open() {
        guard !isOpen else { return }
        isOpen = true
        refresh()
        if mode == .open { onOpen?() }
    }

    func close() {
        isOpen = false
        refresh()
    }

    // MARK: For testing, with made-up sessions and music: mirage://island and mirage://island/music, /needs, /finished, /all, /full, /off

    private struct Demo {
        var sessions: [Agents.Session] = []
        var track: NowPlaying.Track?
        var isFullScreen = false
    }

    func handle(_ path: String) {
        func session(_ id: String, _ title: String, _ state: Agents.Session.State, _ minutes: Double, codex: Bool = false) -> Agents.Session {
            Agents.Session(id: "demo.\(id)", icon: codex ? "ChatGPT" : "Claude", product: codex ? "Codex" : "Claude Code", title: title, state: state,
                           reason: state == .needsYou ? "Needs your approval" : nil, since: Date() - minutes * 60)
        }
        let track = NowPlaying.Track(title: "Night Drive", artist: "The Dunes", app: "com.apple.Music", isPlaying: true, duration: 228, elapsed: 84, time: Date())
        switch path {
        case "music": demo = Demo(track: track)
        case "needs": demo = Demo(sessions: [session("a", "Portfolio site", .needsYou, 0)])
        case "finished":
            demo = Demo(sessions: [session("b", "Menu bar icons", .working, 4)])
            refresh()
            demo = Demo(sessions: [session("b", "Menu bar icons", .idle, 0)])
        case "all":
            demo = Demo(sessions: [session("a", "Portfolio site", .needsYou, 2), session("b", "Menu bar icons", .working, 4),
                                   session("c", "Activity import", .working, 12, codex: true)], track: track)
        case "full": demo = Demo(sessions: [session("d", "Portfolio site", .needsYou, 0)], isFullScreen: true)
        case "off":
            demo = nil
            state = IslandState()
            close()
        default: if isOpen { close() } else { open() }
        }
        refresh()
    }
}

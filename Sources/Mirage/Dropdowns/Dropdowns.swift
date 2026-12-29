import AppKit
import SwiftUI

/// Which dropdown is open, and everything that opens, switches and closes one.
@Observable final class Dropdowns {
    struct Open: Equatable {
        let kind: Dropdown
        let display: CGDirectDisplayID
    }

    /// A display's bar, as far as the dropdowns care.
    struct Place {
        let screen: NSScreen
        let frames: [BarItem: CGRect]
        /// False while the display shows a full-screen app, where there is no bar.
        let isVisible: Bool
    }

    private(set) var open: Open?
    /// The dropdown being drawn. It stays while the window fades out.
    private(set) var card: Dropdown?
    /// The tiles' left edge.
    private(set) var x: CGFloat = 0
    var isAppleMenuOpen = false
    @ObservationIgnored var onOpen: (() -> Void)?

    @ObservationIgnored let rows = TileRows()
    /// When pointing at an item last switched to its dropdown.
    @ObservationIgnored private var hoveredAt = Date.distantPast
    @ObservationIgnored private var panel: DropdownPanel!
    @ObservationIgnored private var place: (CGDirectDisplayID?) -> Place? = { _ in nil }

    func start(_ model: Model, place: @escaping (CGDirectDisplayID?) -> Place?) {
        self.place = place
        panel = DropdownPanel(DropdownStage().environment(rows).environment(model))
        panel.onKey = { [weak self] in self?.press($0) ?? false }
        // A click in any other app. Clicks on the bar and on the tiles go to Mirage itself.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    /// Opens a dropdown, or closes it if it's open. Without a display, on the one you're working on.
    func toggle(_ kind: Dropdown, on display: CGDirectDisplayID? = nil) {
        guard let open, open.kind == kind, display == nil || display == open.display else { return show(kind, on: display) }
        // Pointing at the item just opened it, so a click that follows at once means "open", not "close".
        if Date().timeIntervalSince(hoveredAt) > 0.6 { close() }
    }

    /// With a dropdown open, pointing at another item switches to it, as in the menu bar.
    func hover(_ kind: Dropdown, on display: CGDirectDisplayID) {
        guard let open, open.display == display, open.kind != kind else { return }
        hoveredAt = Date()
        show(kind, on: display)
    }

    private func show(_ kind: Dropdown, on display: CGDirectDisplayID?) {
        guard let place = place(display), place.isVisible, let item = place.frames[.dropdown(kind)] else { return }
        let screen = place.screen.frame, margin: CGFloat = 8
        let x = min(max(item.midX - Tiles<Never>.width / 2, margin), screen.width - margin - Tiles<Never>.width).rounded()
        let isSwitch = open?.display == place.screen.displayID
        let motion: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: isSwitch ? 0.25 : 0.2)
        rows.highlighted = nil
        if !isSwitch {
            onOpen?()
            card = nil
            self.x = x
            panel.setFrame(NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height - BarPanel.height), display: false)
            panel.animationBehavior = .none
            panel.makeKeyAndOrderFront(nil)
        }
        open = Open(kind: kind, display: place.screen.displayID)
        withAnimation(motion) {
            card = kind
            self.x = x
        }
    }

    func close() {
        guard open != nil else { return }
        open = nil
        // The window goes at once, so that the next key press is already your app's. macOS fades out what it showed.
        panel.animationBehavior = .utilityWindow
        panel.orderOut(nil)
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if open == nil { card = nil }
        }
    }

    private func press(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: close()                                    // Esc
        case 125: rows.move(1)                              // down
        case 126: rows.move(-1)                             // up
        case 123: if !rows.adjust(-1) { step(-1) }          // left
        case 124: if !rows.adjust(1) { step(1) }            // right
        case 36, 49, 76: rows.act()                         // Return, Space, Enter
        default: break
        }
        return true
    }

    /// Opens the dropdown `offset` items further along the bar.
    private func step(_ offset: Int) {
        guard let open, let frames = place(open.display)?.frames else { return }
        // A Mac without a battery has no battery item.
        let kinds = Dropdown.allCases.filter { frames[.dropdown($0)] != nil }
        guard let index = kinds.firstIndex(of: open.kind) else { return }
        show(kinds[(index + offset + kinds.count) % kinds.count], on: open.display)
    }

}

/// Draws the open dropdown. When you switch, its tiles glide to the next item while their content changes.
private struct DropdownStage: View {
    @Environment(Dropdowns.self) private var dropdowns
    @Environment(Theme.self) private var theme

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            ZStack(alignment: .top) {
                if let card = dropdowns.card {
                    ZStack(alignment: .top) {
                        content(card).id(card).transition(.opacity)
                    }
                    .onPreferenceChange(TileRowsKey.self) { [rows = dropdowns.rows] in rows.rows = $0 }
                    .transition(.scale(scale: 0.95, anchor: .top).combined(with: .opacity))
                }
            }
            .frame(width: Tiles<Never>.width)
            .padding(.leading, dropdowns.x).padding(.top, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(theme.palette.text)
        .tint(theme.palette.accent)
    }

    @ViewBuilder private func content(_ kind: Dropdown) -> some View {
        switch kind {
        case .agents: AgentTiles()
        case .focus: FocusTiles()
        case .battery: BatteryTiles()
        case .wifi: WiFiTiles()
        case .sound: SoundTiles()
        case .bluetooth: BluetoothTiles()
        case .weather: WeatherTiles()
        case .calendar: CalendarTiles()
        }
    }
}

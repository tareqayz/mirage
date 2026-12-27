import AppKit
import SwiftUI

/// The AeroSpace workspaces the bar shows, the apps in them, and the app in front.
@Observable final class Workspaces {
    struct Space: Identifiable, Equatable {
        let id: String
        let apps: [String]
    }

    private(set) var spaces: [Space] = []
    private(set) var focused = ""
    private(set) var frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""

    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var windows: [AeroSpace.Window] = []
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    /// Passes every AeroSpace event on, for the surprise-switch watcher.
    @ObservationIgnored var onEvent: ((AeroSpace.Event) -> Void)?

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let name = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName
            MainActor.assumeIsolated {
                self?.frontApp = name ?? ""
                self?.refresh()
            }
        }
        Task { [weak self] in
            for await event in AeroSpace.events() { self?.handle(event) }
        }
    }

    private func handle(_ event: AeroSpace.Event) {
        if case .workspace(let name, _) = event {
            // Move the underline at once. The refresh below then brings the windows up to date.
            focused = name
            show()
        }
        onEvent?(event)
        refresh()
    }

    /// Asks AeroSpace for its windows, one request at a time, so that a late answer can't overwrite a newer one.
    func refresh() {
        isStale = true
        guard refreshing == nil else { return }
        refreshing = Task {
            while isStale {
                isStale = false
                guard let windows = await AeroSpace.windows() else { continue }
                if order.isEmpty || !Set(windows.map(\.workspace)).union([focused]).isSubset(of: order) {
                    order = await AeroSpace.workspaces() ?? order
                }
                self.windows = windows
                show()
            }
            refreshing = nil
        }
    }

    private func show() {
        let spaces = Self.spaces(order: order, windows: windows, focused: focused)
        guard spaces != self.spaces else { return }
        self.spaces = spaces
    }

    /// The workspaces with windows, plus the focused one, each with the names of its apps.
    nonisolated static func spaces(order: [String], windows: [AeroSpace.Window], focused: String) -> [Space] {
        let apps = Dictionary(grouping: windows, by: \.workspace).mapValues { windows in
            Set(windows.map(\.app)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
        let known = order.contains(focused) || focused.isEmpty ? order : order + [focused]
        return known.filter { apps[$0] != nil || $0 == focused }.map { Space(id: $0, apps: apps[$0] ?? []) }
    }
}

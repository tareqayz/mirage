import AppKit
import SwiftUI

/// Everything the bar and the dropdowns show.
final class Model {
    let theme = Theme()
    let workspaces = Workspaces()
    let wifi = WiFi()
    let sound = Sound()
    let bluetooth = Bluetooth()
    let weather = Weather()
    let clock = Clock()
    let battery = Battery()
    let focus = Focus(Helper())
    let agents = Agents()
    let nowPlaying = NowPlaying()
    let island = Island()
    let surprises = Surprises()
    let dropdowns = Dropdowns()
}

extension View {
    func environment(_ model: Model) -> some View {
        environment(model.theme).environment(model.workspaces).environment(model.wifi).environment(model.sound)
            .environment(model.bluetooth).environment(model.weather).environment(model.clock).environment(model.surprises)
            .environment(model.dropdowns).environment(model.battery).environment(model.focus).environment(model.agents)
            .environment(model.nowPlaying).environment(model.island)
    }
}

/// One bar per display, and what a click on it does.
final class Bars {
    private struct Bar {
        let panel: BarPanel
        let screen: NSScreen
        let geometry: BarGeometry
    }

    private let model: Model
    private let levels = BarLevelKeeper()
    private var bars: [CGDirectDisplayID: Bar] = [:]

    init(_ model: Model) {
        self.model = model
        model.dropdowns.start(model) { [weak self] display in
            guard let bar = self?.bars[display ?? NSScreen.main?.displayID ?? 0] else { return nil }
            return Dropdowns.Place(screen: bar.screen, frames: bar.geometry.frames, isVisible: bar.panel.isOnActiveSpace)
        }
        model.clock.onTick = { [weak model] in
            model?.theme.update()
            model?.focus.tick()
            model?.agents.refresh()
        }
        model.workspaces.onEvent = { [weak model] in model?.surprises.handle($0) }
        levels.onWindowsChange = { [weak model] in model?.workspaces.refresh() }
        levels.onRead = { [weak self, weak model] windows in
            model?.surprises.look(at: windows)
            let displays = self?.bars.keys.reduce(into: [:]) { $0[$1] = CGDisplayBounds($1) } ?? [:]
            model?.island.refresh(menuBars: TopOfScreen(windows: windows, displays: displays).menuBars)
        }
        model.island.start(model)
        model.island.onOpen = { [weak model] in model?.dropdowns.close() }
        model.dropdowns.onOpen = { [weak model] in model?.island.close() }
        model.nowPlaying.start()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild() } }
        rebuild()
    }

    private func rebuild() {
        model.dropdowns.close()
        for bar in bars.values { bar.panel.orderOut(nil) }
        bars = [:]
        for screen in NSScreen.screens {
            let bar = Bar(panel: BarPanel(screen: screen), screen: screen, geometry: BarGeometry())
            // Beside the notch there are 4 pt of air. Without a notch, the left side may take up to 60 % of the bar.
            let left = screen.auxiliaryTopLeftArea.map { $0.width - 4 } ?? screen.frame.width * 0.6
            let right = screen.auxiliaryTopRightArea.map { $0.width - 4 } ?? screen.frame.width * 0.4
            let view = BarView(geometry: bar.geometry, leftWidth: left, rightWidth: right).environment(model)
            let content = BarContentView(NSHostingView(rootView: view), geometry: bar.geometry)
            content.onPress = { [weak self, weak content] item in
                guard let self, let content else { return }
                self.press(item, on: screen, in: content)
            }
            content.onHover = { [weak self] item in
                if case .dropdown(let kind) = item { self?.model.dropdowns.hover(kind, on: screen.displayID) }
            }
            content.onScroll = { [weak self] item, amount in
                if item == .dropdown(.sound), let sound = self?.model.sound { sound.setLevel(sound.level + amount) }
            }
            bar.panel.contentView = content
            bar.panel.orderFrontRegardless()
            bars[screen.displayID] = bar
        }
        levels.watch(bars.mapValues(\.panel))
        let notched = bars.values.first { $0.screen.auxiliaryTopLeftArea != nil && $0.screen.auxiliaryTopRightArea != nil }
        model.island.move(to: notched.map { bar in
            let left = bar.screen.auxiliaryTopLeftArea?.width ?? 0, right = bar.screen.auxiliaryTopRightArea?.width ?? 0
            return Island.Place(screen: bar.screen, gaps: { (left - bar.geometry.leftWidth, right - bar.geometry.rightWidth) },
                                isFullScreen: { !bar.panel.isOnActiveSpace })
        }, model)
    }

    private func press(_ item: BarItem?, on screen: NSScreen, in view: NSView) {
        let dropdowns = model.dropdowns
        switch item {
        case .dropdown(let kind): dropdowns.toggle(kind, on: screen.displayID)
        case .workspace(let name):
            dropdowns.close()
            AeroSpace.go(to: name)
        case .back:
            dropdowns.close()
            model.surprises.goBack()
        case .apple:
            dropdowns.close()
            dropdowns.isAppleMenuOpen = true
            AppleMenu.show(in: view)
            dropdowns.isAppleMenuOpen = false
        case nil: dropdowns.close()
        }
    }

    /// mirage://sound opens or closes a dropdown and mirage://back undoes a surprise switch, for shortcuts and for testing.
    func open(_ url: URL) {
        guard url.scheme == "mirage", let name = url.host() else { return }
        if let kind = Dropdown(rawValue: name) {
            model.dropdowns.toggle(kind)
        } else if name == "close" {
            model.dropdowns.close()
        } else if name == "island" {
            model.island.handle(url.lastPathComponent)
        } else if name == "back" {
            model.surprises.goBack()
        } else if name == "sky" {
            // For testing: mirage://sky/light, /dark or /auto
            model.theme.forcedLightSky = ["light": true, "dark": false][url.lastPathComponent]
        } else if name == "appearance" {
            // For testing Day and Night without changing the Mac: mirage://appearance/day, /night or /auto
            let names: [String: NSAppearance.Name] = ["day": .aqua, "night": .darkAqua]
            NSApp.appearance = names[url.lastPathComponent].flatMap(NSAppearance.init(named:))
        }
    }
}

import SwiftUI

/// What the bar draws: Apple logo, workspaces and app name left of the notch, status items right of it. There is no
/// background; glyphs and text sit on the wallpaper with a 1 pt shadow.
struct BarView: View {
    nonisolated static let space = "bar"
    let geometry: BarGeometry
    /// The width available on either side of the notch.
    let leftWidth: CGFloat
    let rightWidth: CGFloat

    @Environment(Theme.self) private var theme
    @Environment(Battery.self) private var battery

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                AppleItem(geometry: geometry)
                WorkspaceItems(geometry: geometry)
                FrontAppItem(geometry: geometry)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { geometry.leftWidth = $0 }
            .frame(width: leftWidth, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                AgentsItem().barItem(.dropdown(.agents), in: geometry)
                FocusItem().barItem(.dropdown(.focus), in: geometry)
                if battery.state != nil { BatteryItem().barItem(.dropdown(.battery), in: geometry) }
                WiFiItem().barItem(.dropdown(.wifi), in: geometry)
                SoundItem().barItem(.dropdown(.sound), in: geometry)
                BluetoothItem().barItem(.dropdown(.bluetooth), in: geometry)
                WeatherItem().barItem(.dropdown(.weather), in: geometry)
                ClockItem().barItem(.dropdown(.calendar), in: geometry)
            }
            .padding(.trailing, 13).padding(.top, 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { geometry.rightWidth = $0 }
            .frame(width: rightWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .frame(height: BarPanel.height)
        .shadow(color: theme.palette.shadow, radius: 0, x: 0, y: 1)
        .coordinateSpace(.named(Self.space))
    }
}

/// An SF Symbol at the size of the bar's glyphs.
private struct Glyph: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View { Image(systemName: name).font(.system(size: 15)) }
}

/// Text as wide as what you see of it, so that the gaps in the bar are what you see too. The app glyphs and the Nerd Font
/// carry up to 5 pt of empty space on their right.
private struct InkText: View {
    let string: String
    let font: NSFont

    init(_ string: String, _ name: String, _ size: CGFloat) {
        self.string = string
        font = NSFont(name: name, size: size) ?? .systemFont(ofSize: size)
    }

    var body: some View {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        Text(string).font(Font(font)).fixedSize()
            .frame(width: (ink.width + 1.5).rounded(.down), alignment: .leading)
    }
}

/// The icons of a workspace's apps.
struct AppIconRow: View {
    let apps: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(apps, id: \.self) { app in
                switch AppIcons.icon(for: app) {
                case .glyph(let ligature): InkText(ligature, AppIcons.font, 14).offset(y: 1)
                case .symbol(let name): Image(systemName: name).font(.system(size: 13)).offset(y: 0.5)
                }
            }
        }
    }
}

private struct AppleItem: View {
    let geometry: BarGeometry
    @Environment(Theme.self) private var theme
    @Environment(Dropdowns.self) private var dropdowns

    var body: some View {
        Glyph("apple.logo")
            .foregroundStyle(dropdowns.isAppleMenuOpen ? theme.palette.glow : theme.palette.ink)
            .accessibilityLabel("Apple menu")
            .barItem(.apple, in: geometry)
            .padding(.leading, 14).padding(.trailing, 16)
    }
}

/// The workspaces with windows, plus the one you're in: its name and the glyphs of its apps. A 2 pt line marks the focused
/// one and glides to the next when you switch.
private struct WorkspaceItems: View {
    let geometry: BarGeometry
    @Environment(Theme.self) private var theme
    @Environment(Workspaces.self) private var workspaces
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var line

    var body: some View {
        HStack(spacing: 13) {
            ForEach(workspaces.spaces) { space in
                let isFocused = space.id == workspaces.focused
                HStack(spacing: 4) {
                    InkText(space.id, "HackNF-Bold", 12).offset(y: 0.5)
                    if !space.apps.isEmpty {
                        AppIconRow(apps: space.apps)
                    }
                }
                .foregroundStyle(isFocused ? theme.palette.ink : theme.palette.inkDim)
                .frame(height: BarPanel.height)
                .overlay(alignment: .bottom) {
                    if isFocused {
                        Capsule().fill(theme.palette.glow).frame(height: 2).padding(.bottom, 3)
                            .matchedGeometryEffect(id: "line", in: line)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Workspace \(space.id), \(space.apps.joined(separator: ", "))")
                .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { AeroSpace.go(to: space.id) }
                .barItem(.workspace(space.id), in: geometry)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: workspaces.focused)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: workspaces.spaces)
    }
}

/// The name of the app in front. After a surprise switch it says that this app brought you here, and offers the way back.
private struct FrontAppItem: View {
    let geometry: BarGeometry
    @Environment(Theme.self) private var theme
    @Environment(Workspaces.self) private var workspaces
    @Environment(Surprises.self) private var surprises
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Text(surprises.current?.app ?? workspaces.frontApp).foregroundStyle(theme.palette.ink)
            if surprises.current != nil {
                Text("brought you here").fontWeight(.medium).foregroundStyle(theme.palette.inkMuted)
                HStack(spacing: 3) {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 11, weight: .bold))
                    Text("Back")
                }
                .foregroundStyle(theme.palette.glow)
                .fixedSize()
                .padding(.leading, 6)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { surprises.goBack() }
                .barItem(.back, in: geometry)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.leading, 16).padding(.top, 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: surprises.current)
    }
}

/// Colours an item by its state: glowing while its dropdown is open.
private struct StatusColor: ViewModifier {
    let dropdown: Dropdown
    var isMuted = false
    @Environment(Theme.self) private var theme
    @Environment(Dropdowns.self) private var dropdowns

    func body(content: Content) -> some View {
        let color = dropdowns.open?.kind == dropdown ? theme.palette.glow : isMuted ? theme.palette.inkMuted : theme.palette.ink
        content.foregroundStyle(color)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { dropdowns.toggle(dropdown) }
    }
}

/// How many agents are working or waiting, with a dot when one needs you.
private struct AgentsItem: View {
    @Environment(Agents.self) private var agents
    @Environment(Theme.self) private var theme

    var body: some View {
        HStack(spacing: 4) {
            Glyph("sparkles")
            if agents.active > 0 {
                Text("\(agents.active)").font(.system(size: 13).monospacedDigit()).contentTransition(.numericText())
            }
            if agents.needsYou { Circle().fill(theme.palette.attention).frame(width: 7, height: 7) }
        }
        .modifier(StatusColor(dropdown: .agents, isMuted: agents.active == 0))
        .accessibilityLabel(agents.needsYou ? "Agents, one needs you" : "Agents, \(agents.active) working")
    }
}

private struct FocusItem: View {
    @Environment(Focus.self) private var focus

    var body: some View {
        let mode = focus.currentMode
        Glyph(mode?.symbol ?? "moon")
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 18)
            .modifier(StatusColor(dropdown: .focus, isMuted: mode == nil))
            .accessibilityLabel(mode.map { "Focus, \($0.name)" } ?? "Focus, off")
    }
}

private struct BatteryItem: View {
    @Environment(Battery.self) private var battery
    @Environment(Theme.self) private var theme

    var body: some View {
        if let state = battery.state {
            HStack(spacing: 4) {
                Group {
                    if state.isLow { Glyph(state.symbol).foregroundStyle(theme.palette.attention) } else { Glyph(state.symbol) }
                }
                .contentTransition(.symbolEffect(.replace))
                Text("\(state.percent)%").font(.system(size: 13).monospacedDigit())
            }
            .modifier(StatusColor(dropdown: .battery))
            .accessibilityLabel("Battery, \(state.percent)%\(state.isCharging ? ", charging" : "")")
        }
    }
}

private struct WiFiItem: View {
    @Environment(WiFi.self) private var wifi

    var body: some View {
        Glyph(wifi.isConnected ? "wifi" : "wifi.slash")
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 18)
            .modifier(StatusColor(dropdown: .wifi, isMuted: !wifi.isConnected))
            .accessibilityLabel(wifi.isConnected ? "Wi-Fi, connected" : "Wi-Fi, not connected")
    }
}

private struct SoundItem: View {
    @Environment(Sound.self) private var sound

    var body: some View {
        Glyph(sound.symbol)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 22, alignment: .leading)
            .modifier(StatusColor(dropdown: .sound))
            .accessibilityLabel(sound.isMuted ? "Sound, muted" : "Sound, \(sound.level.formatted(.percent.precision(.fractionLength(0))))")
    }
}

private struct BluetoothItem: View {
    @Environment(Bluetooth.self) private var bluetooth

    var body: some View {
        // SF Symbols has no Bluetooth glyph; these two come from Hack Nerd Font.
        InkText(bluetooth.isOn ? "\u{F00AF}" : "\u{F00B2}", "HackNF-Regular", 15)
            .modifier(StatusColor(dropdown: .bluetooth, isMuted: !(bluetooth.isOn && bluetooth.hasConnection)))
            .accessibilityLabel(bluetooth.isOn ? "Bluetooth" : "Bluetooth, off")
    }
}

private struct WeatherItem: View {
    @Environment(Theme.self) private var theme
    @Environment(Weather.self) private var weather
    @Environment(Clock.self) private var clock

    var body: some View {
        HStack(spacing: 4) {
            let minute = WeatherReport.minute(of: clock.now)
            let symbol = weather.report.map { WeatherReport.symbol($0.now.weatherCode, isNight: $0.today.isNight(at: minute)) }
            Glyph(symbol ?? "sun.max.fill").foregroundStyle(theme.palette.glow)
            if let report = weather.report {
                Text(WeatherReport.degrees(report.now.temp_C)).font(.system(size: 13))
            }
        }
        .modifier(StatusColor(dropdown: .weather))
        .accessibilityLabel(weather.report.map { "Weather, \(WeatherReport.degrees($0.now.temp_C))" } ?? "Weather")
    }
}

private struct ClockItem: View {
    @Environment(Theme.self) private var theme
    @Environment(Clock.self) private var clock

    var body: some View {
        HStack(spacing: 5) {
            Text(Self.text(clock.now, "EEE d")).fontWeight(.medium).foregroundStyle(theme.palette.inkMuted)
            Text(Self.text(clock.now, "h:mm a")).fontWeight(.semibold)
        }
        .font(.system(size: 13).monospacedDigit())
        .modifier(StatusColor(dropdown: .calendar))
    }

    private static let formatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private static func text(_ date: Date, _ format: String) -> String {
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

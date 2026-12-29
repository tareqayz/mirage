import SwiftUI

/// Level, time left, Low Power Mode and the battery's health.
struct BatteryTiles: View {
    @Environment(Battery.self) private var battery
    @Environment(Focus.self) private var focus
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            if let state = battery.state {
                Tile {
                    TileHeader("Battery") {
                        Text("\(state.percent)%").fontWeight(.regular).monospacedDigit().foregroundStyle(theme.palette.textMuted)
                    }
                    Meter(value: Double(state.percent) / 100, isLow: state.isLow).padding(.horizontal, 10).frame(height: 16)
                    if let minutes = state.minutes {
                        TileValue(name: state.isCharging ? "Full in" : "Time left", value: Battery.duration(minutes))
                    }
                    if state.isPluggedIn {
                        let watts = state.watts.map { "\($0) W" } ?? "Connected"
                        TileValue(name: state.isCharging ? "Charging with" : "Power adapter", value: watts)
                    }
                }
            }
            Tile {
                if focus.helper.isInstalled {
                    TileSwitch(title: "Low Power Mode", isOn: battery.isLowPower) { isOn in
                        Task { _ = await focus.helper.run("lowpower:\(isOn ? "on" : "off")") }
                    }
                } else {
                    TileValue(name: "Low Power Mode", value: battery.isLowPower ? "On" : "Off")
                    HelperRow()
                }
            }
            if let health = battery.health {
                Tile {
                    TileValue(name: "Maximum capacity", value: health.capacity)
                    TileValue(name: "Cycles", value: "\(health.cycles)")
                }
            }
            SettingsPill(title: "Battery Settings…", pane: "com.apple.Battery-Settings.extension")
        }
        .task { await battery.readHealth() }
    }
}

/// A thin bar that fills from the left.
struct Meter: View {
    let value: Double
    var isLow = false
    @Environment(Theme.self) private var theme

    var body: some View {
        GeometryReader { space in
            Capsule().fill(theme.palette.disc)
                .overlay(alignment: .leading) {
                    Capsule().fill(isLow ? theme.palette.attention : theme.palette.accent).frame(width: max(6, space.size.width * min(max(value, 0), 1)))
                }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// Offers to add the shortcut that Focus and Low Power Mode need.
struct HelperRow: View {
    @Environment(Focus.self) private var focus
    @Environment(Dropdowns.self) private var dropdowns
    @Environment(Theme.self) private var theme

    var body: some View {
        TileRow("helper", act: {
            focus.install()
            dropdowns.close()
        }) {
            Image(systemName: "square.2.layers.3d.fill").foregroundStyle(theme.palette.accent)
            Text(focus.isInstalling ? "Add it in Shortcuts…" : "Add a shortcut to switch it")
        }
    }
}

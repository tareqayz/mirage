import SwiftUI

/// The switch and your paired devices. A click connects or disconnects one.
struct BluetoothTiles: View {
    @Environment(Bluetooth.self) private var bluetooth
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            Tile {
                TileSwitch(title: "Bluetooth", isOn: bluetooth.isOn) { bluetooth.setOn($0) }
                if !bluetooth.isAllowed {
                    TileRow("allow", height: 28, act: { Settings.open("com.apple.preference.security?Privacy_Bluetooth") }) {
                        Text("Allow Bluetooth to see your devices…").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                    }
                }
            }
            if bluetooth.isOn, !bluetooth.devices.isEmpty {
                Tile {
                    let count = bluetooth.devices.count(where: \.isConnected)
                    TileCaption(title: "Devices", value: count > 0 ? "\(count) connected" : "")
                    ForEach(bluetooth.devices.prefix(5)) { device in
                        TileRow("device.\(device.id)", act: { bluetooth.toggle(device) }) {
                            Disc(symbol: device.symbol, isOn: device.isConnected)
                            Text(device.name).truncationMode(.middle)
                            Spacer()
                            status(of: device)
                        }
                        .accessibilityValue(device.isConnected ? "Connected" : "Not connected")
                    }
                }
                .transition(.opacity)
            }
            SettingsPill(title: "Bluetooth Settings…", pane: "com.apple.BluetoothSettings")
        }
        .animation(.snappy(duration: 0.25), value: bluetooth.isOn)
        .animation(.snappy(duration: 0.25), value: bluetooth.devices)
        .task { await bluetooth.watch() }
    }

    @ViewBuilder private func status(of device: Bluetooth.Device) -> some View {
        Group {
            if bluetooth.busy.contains(device.id) {
                ProgressView().controlSize(.small)
            } else if bluetooth.failed == device.id {
                Text("Couldn’t connect")
            } else if device.isConnected, let battery = device.battery {
                HStack(spacing: 4) {
                    Text("\(battery)%").monospacedDigit()
                    Image(systemName: Bluetooth.Device.batterySymbol(battery)).font(.system(size: 13))
                }
            }
        }
        .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
    }
}

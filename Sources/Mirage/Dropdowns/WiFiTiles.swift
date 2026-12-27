import SwiftUI

/// The switch, the network you're on, and the known ones you could join instead.
struct WiFiTiles: View {
    @Environment(WiFi.self) private var wifi
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            Tile {
                TileSwitch(title: "Wi-Fi", isOn: wifi.isOn) { wifi.setOn($0) }
                if wifi.isOn { current }
            }
            if wifi.isOn, wifi.link != nil {
                Tile {
                    if let address = wifi.address { TileValue(name: "IP address", value: address) }
                    if let router = wifi.router { TileValue(name: "Router", value: router) }
                    if let link = wifi.link { TileValue(name: "Signal", value: "\(link.signal.formatted()) dBm".replacing("-", with: "−")) }
                }
            }
            if wifi.isOn, !wifi.nearby.isEmpty {
                Tile {
                    TileCaption(title: "Known networks nearby")
                    ForEach(wifi.nearby, id: \.self) { name in
                        TileRow("network.\(name)", act: { wifi.join(name) }) {
                            Disc(symbol: name.contains("iPhone") ? "iphone" : "wifi", isOn: false)
                            Text(name).truncationMode(.middle)
                            Spacer()
                            if wifi.joining == name { ProgressView().controlSize(.small) }
                            if wifi.failed == name {
                                Text("Couldn’t join").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
            SettingsPill(title: "Wi-Fi Settings…", pane: "com.apple.wifi-settings-extension")
        }
        .animation(.snappy(duration: 0.25), value: wifi.isOn)
        .animation(.snappy(duration: 0.25), value: wifi.nearby)
        .task { await wifi.watch() }
    }

    @ViewBuilder private var current: some View {
        HStack(spacing: 10) {
            Disc(symbol: wifi.link == nil ? "wifi.slash" : "wifi", isOn: wifi.link != nil)
            VStack(alignment: .leading, spacing: 1) {
                Text(wifi.link.map { $0.name ?? "Connected" } ?? "Not connected").truncationMode(.middle)
                if let link = wifi.link {
                    Text([link.band, "\(link.rate.formatted()) Mb/s"].compactMap(\.self).joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                }
            }
        }
        .padding(.horizontal, 10).frame(height: 42)
        .accessibilityElement(children: .combine)
        if !wifi.canSeeNames {
            TileRow("names", height: 28, act: wifi.askForNames) {
                Text("Allow Location to see network names…").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
            }
        }
    }
}

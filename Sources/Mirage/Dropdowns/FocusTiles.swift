import SwiftUI

/// Your Focus modes. A click switches one on or off.
struct FocusTiles: View {
    @Environment(Focus.self) private var focus
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            Tile {
                TileHeader("Focus") {
                    Text(status).fontWeight(.regular).monospacedDigit().foregroundStyle(theme.palette.textMuted)
                }
                if focus.helper.isInstalled {
                    ForEach(focus.modes.prefix(8)) { mode in
                        let isOn = focus.current == mode.name
                        TileRow("focus.\(mode.id)", act: { focus.toggle(mode) }) {
                            Disc(symbol: mode.symbol, isOn: isOn)
                            Text(mode.name)
                            Spacer()
                            if focus.busy == mode.id {
                                ProgressView().controlSize(.small)
                            } else if focus.failed == mode.id {
                                Text("Didn’t switch").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                            }
                        }
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                } else {
                    HelperRow()
                }
            }
            if focus.current != nil {
                HStack(spacing: Tiles<Never>.gap) {
                    ForEach([1, 2], id: \.self) { hours in
                        Pill(id: "end.\(hours)", symbol: "timer", title: "\(hours) h") { focus.end(after: hours) }
                    }
                    Pill(id: "end.never", symbol: "infinity", title: "No end", isOn: focus.endsAt == nil) { focus.end(after: nil) }
                }
                .transition(.opacity)
            }
            SettingsPill(title: "Focus Settings…", pane: "com.apple.Focus-Settings.extension")
        }
        .animation(.snappy(duration: 0.25), value: focus.current)
        .task { await focus.refresh() }
    }

    private var status: String {
        guard focus.helper.isInstalled else { return "" }
        guard focus.current != nil else { return "Off" }
        return focus.endsAt.map { "Until \($0.formatted(date: .omitted, time: .shortened))" } ?? "On"
    }
}

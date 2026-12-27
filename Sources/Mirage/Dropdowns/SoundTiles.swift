import SwiftUI

/// Level, output device and mute.
struct SoundTiles: View {
    @Environment(Sound.self) private var sound
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            Tile {
                TileHeader("Sound") {
                    Text(sound.isMuted ? "Muted" : sound.level.formatted(.percent.precision(.fractionLength(0))))
                        .fontWeight(.regular).monospacedDigit().foregroundStyle(theme.palette.textMuted)
                }
                TileRow(control: "level", height: 30, adjust: { sound.setLevel(sound.level + $0 / 16) }) {
                    Image(systemName: "speaker.fill").foregroundStyle(theme.palette.textMuted)
                    Slider(value: Binding { sound.level } set: { sound.setLevel($0) }) { Text("Volume") }
                        .labelsHidden().disabled(!sound.hasLevel)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(theme.palette.textMuted)
                }
                .padding(.bottom, 2)
            }
            Tile {
                ForEach(sound.outputs) { output in
                    TileRow("output.\(output.id)", act: { sound.select(output) }) {
                        Disc(symbol: output.symbol, isOn: output.id == sound.current)
                        Text(output.name).truncationMode(.middle)
                    }
                    .accessibilityAddTraits(output.id == sound.current ? .isSelected : [])
                }
            }
            HStack(spacing: Tiles<Never>.gap) {
                Pill(id: "mute", symbol: "speaker.slash.fill", title: "Mute", isOn: sound.isMuted) { sound.setMuted(!sound.isMuted) }
                SettingsPill(pane: "com.apple.Sound-Settings.extension")
            }
        }
    }
}

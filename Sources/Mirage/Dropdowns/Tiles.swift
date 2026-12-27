import SwiftUI

/// The layout every dropdown shares: a 288 pt column of separate glass tiles, like Control Center.
struct Tiles<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: Tiles<Never>.gap) { content }
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .frame(width: Tiles<Never>.width)
    }
}

extension Tiles where Content == Never {
    static var width: CGFloat { 288 }
    static var gap: CGFloat { 8 }
}

/// One piece of glass.
struct Tile<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(radius: 22)
    }
}

extension View {
    /// Apple's standard glass. It adapts to what is behind it, and to the Liquid Glass setting in System Settings.
    func glass(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return clipShape(shape).glassEffect(.regular, in: shape)
    }
}

/// The rows you can use in the open dropdown, from top to bottom, and the highlighted one. The pointer and the arrow keys
/// share the highlight, as in a menu.
@Observable final class TileRows {
    struct Row: Equatable {
        let id: String
        var act: (() -> Void)?
        /// Moves a slider one step down (-1) or up (1).
        var adjust: ((Double) -> Void)?
        static func == (a: Row, b: Row) -> Bool { a.id == b.id }
    }

    var highlighted: String?
    /// Whether the arrow keys moved the highlight last. Rows with a slider or a switch show the highlight only then.
    private(set) var isUsingKeys = false
    @ObservationIgnored var rows: [Row] = []

    private var row: Row? { rows.first { $0.id == highlighted } }

    func move(_ offset: Int) {
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex { $0.id == highlighted }
        let next = index.map { ($0 + offset + rows.count) % rows.count } ?? (offset > 0 ? 0 : rows.count - 1)
        highlighted = rows[next].id
        isUsingKeys = true
    }

    func hover(_ id: String, isInside: Bool) {
        isUsingKeys = false
        if isInside { highlighted = id } else if highlighted == id { highlighted = nil }
    }

    func act() { row?.act?() }

    /// Returns false if the highlighted row has nothing to adjust.
    func adjust(_ step: Double) -> Bool {
        guard let adjust = row?.adjust else { return false }
        adjust(step)
        return true
    }
}

/// How the rows of a dropdown tell `TileRows` about themselves, in the order they appear.
struct TileRowsKey: PreferenceKey {
    static let defaultValue: [TileRows.Row] = []
    static func reduce(value: inout [TileRows.Row], nextValue: () -> [TileRows.Row]) { value += nextValue() }
}

/// A row you can use. It highlights under the pointer and takes clicks over its whole width.
struct TileRow<Content: View>: View {
    private let row: TileRows.Row
    private let height: CGFloat
    private let radius: CGFloat
    private let isButton: Bool
    private let content: Content
    @Environment(TileRows.self) private var rows
    @Environment(Theme.self) private var theme

    init(_ id: String, height: CGFloat = 36, radius: CGFloat = 16, act: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        row = TileRows.Row(id: id, act: act)
        (self.height, self.radius, isButton, self.content) = (height, radius, true, content())
    }

    /// A row around a slider or a switch, which handles its own clicks. The keyboard uses `act` (Return) and `adjust` (left and right).
    init(control id: String, height: CGFloat, act: (() -> Void)? = nil, adjust: ((Double) -> Void)? = nil, @ViewBuilder content: () -> Content) {
        row = TileRows.Row(id: id, act: act, adjust: adjust)
        (self.height, radius, isButton, self.content) = (height, 16, false, content())
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let isHighlighted = rows.highlighted == row.id && (isButton || rows.isUsingKeys)
        let label = HStack(spacing: 10) { content }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .background(shape.fill(isHighlighted ? theme.palette.hover : .clear))
            .contentShape(.rect)
        Group {
            if isButton, let act = row.act {
                Button(action: act) { label }.buttonStyle(RowStyle(shape: shape, pressed: theme.palette.hover))
            } else {
                label
            }
        }
        .onHover { rows.hover(row.id, isInside: $0) }
        .preference(key: TileRowsKey.self, value: [row])
    }
}

private struct RowStyle: ButtonStyle {
    let shape: RoundedRectangle
    let pressed: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(shape.fill(configuration.isPressed ? pressed : .clear))
    }
}

/// A tile's title, with a value at the right.
struct TileHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title).fontWeight(.semibold)
            Spacer()
            trailing
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

/// A tile's title with a switch. Only the switch takes clicks, so that a stray one doesn't cut your connection.
struct TileSwitch: View {
    let title: String
    let isOn: Bool
    let set: (Bool) -> Void

    var body: some View {
        TileRow(control: "power", height: 32, act: { set(!isOn) }) {
            Text(title).fontWeight(.semibold)
            Spacer()
            Toggle(title, isOn: Binding { isOn } set: { set($0) }).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A small title above a group of rows, with a value at the right.
struct TileCaption: View {
    let title: String
    var value = ""
    @Environment(Theme.self) private var theme

    var body: some View {
        HStack {
            Text(title).fontWeight(.semibold)
            Spacer()
            Text(value)
        }
        .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
        .padding(.horizontal, 10).frame(height: 24)
    }
}

/// A name and its value on one line.
struct TileValue: View {
    let name: String
    let value: String
    @Environment(Theme.self) private var theme

    var body: some View {
        HStack {
            Text(name).fontWeight(.regular).foregroundStyle(theme.palette.textMuted)
            Spacer()
            Text(value).monospacedDigit().contentTransition(.numericText())
        }
        .padding(.horizontal, 10).frame(height: 26)
    }
}

/// A symbol on a round disc, filled with the accent colour when it's the current one.
struct Disc: View {
    let symbol: String
    let isOn: Bool
    @Environment(Theme.self) private var theme

    var body: some View {
        Image(systemName: symbol).font(.system(size: 13))
            .foregroundStyle(isOn ? theme.palette.onAccent : theme.palette.text)
            .frame(width: 26, height: 26)
            .background(isOn ? theme.palette.accent : theme.palette.disc, in: .circle)
            .padding(.leading, -4)
    }
}

/// A round button below the tiles. When it's on, it fills with the accent colour.
struct Pill: View {
    let id: String
    let symbol: String
    let title: String
    var isOn = false
    var opensApp = false
    let act: () -> Void
    @Environment(Theme.self) private var theme

    var body: some View {
        TileRow(id, radius: 18, act: act) {
            Image(systemName: symbol)
            Text(title)
            if opensApp {
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
            }
        }
        .foregroundStyle(isOn ? theme.palette.onAccent : theme.palette.text)
        .background(isOn ? theme.palette.accent : .clear)
        .glass(radius: 18)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The last button of a dropdown, which opens the settings behind it.
struct SettingsPill: View {
    var title = "Settings…"
    let pane: String
    @Environment(Dropdowns.self) private var dropdowns

    var body: some View {
        Pill(id: "settings", symbol: "gearshape.fill", title: title) {
            dropdowns.close()
            Settings.open(pane)
        }
    }
}

/// The last button of a dropdown, which opens the app behind it.
struct AppPill: View {
    let symbol: String
    let app: String
    @Environment(Dropdowns.self) private var dropdowns

    var body: some View {
        Pill(id: "app", symbol: symbol, title: "Open \(app)", opensApp: true) {
            dropdowns.close()
            NSWorkspace.shared.open(URL(filePath: "/System/Applications/\(app).app"))
        }
    }
}

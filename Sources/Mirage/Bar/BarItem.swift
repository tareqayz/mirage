import SwiftUI

/// The dropdowns, in bar order.
nonisolated enum Dropdown: String, CaseIterable {
    case agents, focus, battery, wifi, sound, bluetooth, weather, calendar
}

/// Everything in the bar that reacts to the mouse.
nonisolated enum BarItem: Hashable {
    case apple
    case workspace(String)
    /// The way back after a surprise switch
    case back
    case dropdown(Dropdown)
}

/// Where the items of one bar are, as reported by SwiftUI.
final class BarGeometry {
    fileprivate(set) var frames: [BarItem: CGRect] = [:]
    /// How much of the bar the items take on either side. The island in the notch keeps clear of them.
    var leftWidth: CGFloat = 0
    var rightWidth: CGFloat = 0

    func item(at x: CGFloat) -> BarItem? { Self.item(at: x, in: frames) }

    /// The item at `x`. Items reach halfway into the gaps beside them, and the outer ones to the corners of the screen, so
    /// there are no dead spots between them.
    nonisolated static func item(at x: CGFloat, in frames: [BarItem: CGRect]) -> BarItem? {
        func distance(_ frame: CGRect) -> CGFloat { max(frame.minX - x, x - frame.maxX, 0) }
        guard let nearest = frames.min(by: { distance($0.value) < distance($1.value) }) else { return nil }
        let isInCorner = frames.values.allSatisfy { x < $0.minX } || frames.values.allSatisfy { x > $0.maxX }
        return distance(nearest.value) <= 8 || isInCorner ? nearest.key : nil
    }
}

extension View {
    /// Makes this part of the bar react to the mouse as `item`.
    func barItem(_ item: BarItem, in geometry: BarGeometry) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(BarView.space)) } action: { geometry.frames[item] = $0 }
            .onDisappear { geometry.frames[item] = nil }
    }
}

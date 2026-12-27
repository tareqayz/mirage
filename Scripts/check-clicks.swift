// Asks macOS which window gets a click at points all along the bar, left and right of the notch. On macOS 27, an invisible
// strip of MenuBarAgent covers the menu bar's area while the menu bar is hidden, and clicks only reach a bar above it.
import AppKit

_ = NSApplication.shared // without this, macOS answers "no window" everywhere
let screen = NSScreen.screens[0]

func owners() -> [Int: String] {
    let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return list.reduce(into: [:]) { result, window in
        guard let number = window[kCGWindowNumber as String] as? Int else { return }
        result[number] = "\(window[kCGWindowOwnerName as String] as? String ?? "?") (level \(window[kCGWindowLayer as String] as? Int ?? 0))"
    }
}

let names = owners()
guard names.values.contains(where: { $0.hasPrefix("Mirage") }) else {
    print("Mirage's bar isn't in view: start it, and leave full-screen apps.")
    exit(2)
}
let left = 0..<Int(screen.auxiliaryTopLeftArea?.maxX ?? screen.frame.midX)
let right = Int(screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX)..<Int(screen.frame.maxX)
var counts: [String: Int] = [:]
for x in Array(left) + Array(right) where x % 4 == 0 {
    let point = NSPoint(x: CGFloat(x) + 0.5, y: screen.frame.maxY - 16)
    counts[names[NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)] ?? "no window", default: 0] += 1
}
for (owner, count) in counts.sorted(by: { $0.value > $1.value }) { print("\(count) of \(counts.values.reduce(0, +)) points: \(owner)") }
exit(counts.keys.allSatisfy { $0.hasPrefix("Mirage") } ? 0 : 1)

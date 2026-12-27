import AppKit

// Draws text at its true weight. By default macOS thickens light text, which made the bar look bolder than designed.
UserDefaults.standard.set(0, forKey: "AppleFontSmoothing")

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

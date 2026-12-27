import Foundation

/// What you did last that can explain why another app came to the front. Times are seconds of system uptime.
nonisolated struct Intent {
    /// One of AeroSpace's shortcuts fired.
    var shortcut = -Double.infinity
    /// You clicked, or let go of the mouse button. Clicks sent by software don't count.
    var click = -Double.infinity
    /// You pressed or released ⌘, ⌥, ⌃ or ⇧, as in ⌘-Tab. Letters alone don't count: you may be typing when an app takes over.
    var modifier = -Double.infinity
    /// Spotlight or Raycast was on screen.
    var launcher = -Double.infinity
    /// The app in front quit, so macOS moved on to the next one.
    var quit = -Double.infinity
    /// The apps you started, by bundle identifier. They come to the front once they have finished opening.
    var launches: [String: Double] = [:]

    func explains(_ bundleID: String?, at time: Double) -> Bool {
        shortcut > time - 2 || click > time - 2 || modifier > time - 1.2 || launcher > time - 2 || quit > time - 1
            || bundleID.flatMap { launches[$0] }.map { $0 > time - 30 } ?? false
    }
}

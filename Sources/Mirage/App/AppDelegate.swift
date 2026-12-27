import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var bars: Bars?

    func applicationDidFinishLaunching(_ notification: Notification) {
        bars = Bars(Model())
        // Starts at login. If you switch it off in System Settings > General > Login Items, it stays off.
        if [.notRegistered, .notFound].contains(SMAppService.mainApp.status) {
            do { try SMAppService.mainApp.register() } catch { NSLog("Start at login failed: \(error)") }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { bars?.open(url) }
    }
}

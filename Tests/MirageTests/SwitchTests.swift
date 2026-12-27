import Foundation
import Testing
@testable import Mirage

@Test func knowsWhatYouDid() {
    func explained(_ change: (inout Intent) -> Void, app: String? = "com.figma.Desktop") -> Bool {
        var intent = Intent()
        change(&intent)
        return intent.explains(app, at: 100)
    }
    #expect(!explained { _ in })
    // A shortcut, a click, ⌘-Tab, Spotlight, an app that quit
    #expect(explained { $0.shortcut = 99 } && !explained { $0.shortcut = 97 })
    #expect(explained { $0.click = 98.5 } && !explained { $0.click = 97 })
    #expect(explained { $0.modifier = 99.9 } && !explained { $0.modifier = 98 })
    #expect(explained { $0.launcher = 99 } && !explained { $0.launcher = 90 })
    #expect(explained { $0.quit = 99.5 } && !explained { $0.quit = 95 })
    // An app you started comes to the front when it has finished opening, but that explains no other app.
    #expect(explained { $0.launches["com.figma.Desktop"] = 80 } && !explained { $0.launches["com.figma.Desktop"] = 60 })
    #expect(!explained({ $0.launches["com.figma.Desktop"] = 80 }, app: "app.zen-browser.zen"))
    #expect(!explained({ $0.launches["com.figma.Desktop"] = 80 }, app: nil))
}

@Test func recognizesALauncher() {
    func window(_ owner: String, width: Double, alpha: Double = 1) -> [String: Any] {
        ["kCGWindowOwnerName": owner, "kCGWindowAlpha": alpha, "kCGWindowBounds": ["X": 0.0, "Y": 0.0, "Width": width, "Height": 59.0]]
    }
    #expect(Surprises.showsLauncher([window("Figma", width: 1200), window("Raycast", width: 750)]))
    #expect(!Surprises.showsLauncher([window("Raycast", width: 30), window("Siri", width: 640, alpha: 0), window("Figma", width: 1200)]))
}

@Test func writesTheSwitchLog() {
    let surprise = Surprises.Surprise(app: "Figma", from: "1", to: "4")
    var intent = Intent()
    intent.click = 66
    let line = SwitchLog.line(surprise, at: Date(timeIntervalSince1970: 1_798_000_000), intent, 100, askedBy: "ChatGPT")
    #expect(line.contains(/^20\d\d-\d\d-\d\d \d\d:\d\d:\d\d  1 → 4  Figma  asked by ChatGPT  \(last click 34 s, last modifier key never before\)$/))
    #expect(!SwitchLog.line(surprise, at: .now, intent, 100, askedBy: nil).contains("asked"))
}

@Test func findsWhoAsked() {
    // As printed by Support/who-switched
    let table = """
    time          came to the front       asked by                last key before
    10:28:41.087  Claude                  AeroSpace               0.2 s
    10:28:46.690  Figma                   ChatGPT                 12.0 s   <-- no key
    10:28:49.120  A very long app name i  itself                  0.2 s
    """
    #expect(SwitchLog.asker(of: "Figma", in: table) == "ChatGPT")
    #expect(SwitchLog.asker(of: "A very long app name indeed", in: table) == "itself")
    #expect(SwitchLog.asker(of: "Zen", in: table) == nil)
    #expect(SwitchLog.asker(of: "Figma", in: "No app came to the front in the last 1 minutes.") == nil)
}

import AppKit
import CoreAudio
import Testing
@testable import Mirage

@Test func readsAeroSpaceEvents() {
    func event(_ line: String) -> AeroSpace.Event? { AeroSpace.Event(line: Data(line.utf8)) }
    #expect(event(#"{"_event":"focused-workspace-changed","prevWorkspace":"1","workspace":"3"}"#) == .workspace("3", previous: "1"))
    #expect(event(#"{"_event":"focus-changed","windowId":298,"workspace":"1"}"#) == .focus(window: 298, workspace: "1"))
    #expect(event(#"{"_event":"focus-changed","windowId":null,"workspace":"5"}"#) == .focus(window: nil, workspace: "5"))
    #expect(event(#"{"_event":"binding-triggered","mode":"main","binding":"alt-3"}"#) == .shortcut("alt-3"))
    #expect(event(#"{"_event":"mode-changed","mode":"main"}"#) == .other("mode-changed"))
    #expect(event("Can't connect to AeroSpace server") == nil)
}

@Test func showsWorkspacesWithWindowsPlusTheFocusedOne() throws {
    let json = """
    [{"app-bundle-id":"com.figma.Desktop","app-name":"Figma","window-id":467,"workspace":"4"},
     {"app-bundle-id":"com.googlecode.iterm2","app-name":"iTerm2","window-id":298,"workspace":"1"},
     {"app-bundle-id":"com.googlecode.iterm2","app-name":"iTerm2","window-id":299,"workspace":"1"},
     {"app-bundle-id":"com.apple.Safari","app-name":"Safari","window-id":300,"workspace":"1"},
     {"app-bundle-id":null,"app-name":"cursor","window-id":301,"workspace":"1"}]
    """
    let windows = try JSONDecoder().decode([AeroSpace.Window].self, from: Data(json.utf8))
    let spaces = Workspaces.spaces(order: ["1", "2", "3", "4", "A"], windows: windows, focused: "3")
    #expect(spaces.map(\.id) == ["1", "3", "4"])
    #expect(spaces[0].apps == ["cursor", "iTerm2", "Safari"])
    #expect(spaces[1].apps.isEmpty)
    #expect(Workspaces.spaces(order: ["1"], windows: [], focused: "new").map(\.id) == ["new"])
}

@Test func itemsLeaveNoDeadSpotsBetweenThem() {
    // Positions from the 1512 pt bar.
    let frames: [BarItem: CGRect] = [
        .apple: CGRect(x: 14, y: 0, width: 13, height: 32), .workspace("1"): CGRect(x: 43, y: 0, width: 25, height: 32),
        .dropdown(.wifi): CGRect(x: 1250, y: 0, width: 18, height: 32), .dropdown(.sound): CGRect(x: 1282, y: 0, width: 22, height: 32),
        .dropdown(.calendar): CGRect(x: 1399, y: 0, width: 99, height: 32),
    ]
    #expect(BarGeometry.item(at: 0, in: frames) == .apple)
    #expect(BarGeometry.item(at: 34, in: frames) == .apple)
    #expect(BarGeometry.item(at: 36, in: frames) == .workspace("1"))
    #expect(BarGeometry.item(at: 1274, in: frames) == .dropdown(.wifi))
    #expect(BarGeometry.item(at: 1276, in: frames) == .dropdown(.sound))
    #expect(BarGeometry.item(at: 1511, in: frames) == .dropdown(.calendar))
    #expect(BarGeometry.item(at: 700, in: frames) == nil)
    #expect(BarGeometry.item(at: 20, in: [:]) == nil)
}

@Test func soundSymbolsFollowLevelAndDevice() {
    #expect(Sound.symbol(level: 0.8, isMuted: true) == "speaker.slash.fill")
    #expect(Sound.symbol(level: 0, isMuted: false) == "speaker.slash.fill")
    #expect(Sound.symbol(level: 0.25, isMuted: false) == "speaker.wave.1.fill")
    #expect(Sound.symbol(level: 0.59, isMuted: false) == "speaker.wave.2.fill")
    #expect(Sound.symbol(level: 0.6, isMuted: false) == "speaker.wave.3.fill")
    #expect(Sound.symbol(name: "Alex's AirPods Pro", transport: kAudioDeviceTransportTypeBluetooth) == "airpods.pro")
    #expect(Sound.symbol(name: "MacBook Pro Speakers", transport: kAudioDeviceTransportTypeBuiltIn) == "laptopcomputer")
    #expect(Sound.symbol(name: "External Headphones", transport: kAudioDeviceTransportTypeBuiltIn) == "headphones")
}

@Test func arrowKeysWalkThroughTheRowsAndWrapAround() {
    let rows = TileRows()
    var log: [String] = []
    rows.rows = [.init(id: "level", adjust: { log.append("level \($0)") }), .init(id: "mute", act: { log.append("mute") })]
    #expect(!rows.adjust(1))
    rows.move(1)
    #expect(rows.highlighted == "level" && rows.adjust(-1))
    rows.move(1)
    rows.act()
    #expect(!rows.adjust(1))
    rows.move(1)
    #expect(rows.highlighted == "level")
    rows.move(-1)
    #expect(rows.highlighted == "mute")
    #expect(log == ["level -1.0", "mute"])
}

@Test func monthGridStartsOnTheRightDay() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    calendar.timeZone = .gmt
    let christmasEve = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
    let month = Month(of: christmasEve, calendar: calendar)
    #expect(month.weekdays == ["S", "M", "T", "W", "T", "F", "S"])
    #expect(month.weeks.count == 5 && month.today == 24)
    #expect(month.weeks[0] == [nil, nil, 1, 2, 3, 4, 5])
    #expect(month.weeks[4] == [27, 28, 29, 30, 31, nil, nil])
    calendar.firstWeekday = 2
    #expect(Month(of: christmasEve, calendar: calendar).weeks[0] == [nil, 1, 2, 3, 4, 5, 6])
}

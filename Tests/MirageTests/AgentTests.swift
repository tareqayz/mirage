import Foundation
import IOKit.ps
import Testing
@testable import Mirage

@Test func readsClaudeCodeSessions() throws {
    func session(_ rest: String) -> Agents.Session? {
        AgentFiles.claudeSession(Data(#"{"pid":42,"sessionId":"a","cwd":"/tmp/site","statusUpdatedAt":1798347169233,\#(rest)}"#.utf8))
    }
    let waiting = try #require(session(#""name":"Portfolio","status":"waiting","waitingFor":"permission prompt""#))
    #expect(waiting.state == .needsYou && waiting.reason == "Needs your approval" && waiting.title == "Portfolio" && waiting.pid == 42)
    #expect(session(#""status":"busy""#)?.state == .working)
    #expect(session(#""status":"busy""#)?.title == "site")
    #expect(session(#""status":"idle""#)?.state == .idle)
    #expect(session(#""kind":"interactive""#) == nil)
}

@Test func knowsWhetherCodexIsWorking() throws {
    func line(_ time: String, _ type: String) -> String { #"{"timestamp":"2026-12-17T22:\#(time).885Z","type":"event_msg","payload":{"type":"\#(type)"}}"# }
    let done = line("43:55", "task_started") + "\n" + line("47:34", "task_complete") + "\n" + line("47:35", "token_count")
    #expect(AgentFiles.codexTask(in: done)?.isWorking == false)
    let again = try #require(AgentFiles.codexTask(in: "cut off\"}\n" + done + "\n" + line("53:16", "task_started")))
    #expect(again.isWorking && again.since > Date(timeIntervalSince1970: 1_797_547_000))
    #expect(AgentFiles.codexTask(in: line("47:35", "token_count")) == nil)
}

@Test func findsProcesses() throws {
    let me = try #require(AgentFiles.process(getpid()))
    #expect(me.parent == getppid() && me.startedAt < Date())
    #expect(AgentFiles.process(1) != nil) // belongs to root
}

@Test func tellsTheAge() {
    let now = Date()
    func age(_ seconds: Double) -> String { AgentTiles.age(since: now.addingTimeInterval(-seconds), now: now) }
    #expect(age(10) == "now")
    #expect(age(300) == "5 min")
    #expect(age(7300) == "2 h")
    #expect(age(200_000) == "2 d")
}

@Test func readsTheBattery() throws {
    var source: [String: Any] = [kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSCurrentCapacityKey: 70, kIOPSMaxCapacityKey: 100,
                                 kIOPSIsChargingKey: true, kIOPSPowerSourceStateKey: kIOPSACPowerValue, kIOPSTimeToFullChargeKey: 61]
    let charging = try #require(Battery.state(source, watts: 86))
    #expect(charging == .init(percent: 70, isCharging: true, isPluggedIn: true, minutes: 61, watts: 86))
    source[kIOPSIsChargingKey] = false
    source[kIOPSPowerSourceStateKey] = kIOPSBatteryPowerValue
    source[kIOPSTimeToEmptyKey] = -1
    source[kIOPSCurrentCapacityKey] = 12
    let low = try #require(Battery.state(source, watts: 86))
    #expect(low.isLow && low.minutes == nil && low.watts == nil)
    #expect(Battery.duration(61) == "1 h 1 min")
    let report = #"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_cycle_count":412,"sppower_battery_health_maximum_capacity":"88%"}}]}"#
    #expect(Battery.health(in: Data(report.utf8)) == .init(capacity: "88%", cycles: 412))
}

@Test func readsFocusModesAndWritesTheShortcut() throws {
    let file = """
    {"data":[{"modeConfigurations":{
      "com.apple.focus.work":{"mode":{"name":"Work","modeIdentifier":"com.apple.focus.work","symbolImageName":"briefcase.fill"}},
      "com.apple.donotdisturb.mode.default":{"mode":{"name":"Do Not Disturb","modeIdentifier":"com.apple.donotdisturb.mode.default"}}}}]}
    """
    let modes = try #require(Focus.modes(in: Data(file.utf8)))
    #expect(modes.map(\.name) == ["Do Not Disturb", "Work"])
    let shortcut = Helper.shortcut(modes)
    let actions = try #require(shortcut["WFWorkflowActions"] as? [[String: Any]])
    #expect(actions.count == 23) // input, 4 for "focus?", 3 for each of 6 switches
    #expect(PropertyListSerialization.propertyList(shortcut, isValidFor: .binary))
}

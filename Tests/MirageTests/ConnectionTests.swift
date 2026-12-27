import Foundation
import Testing
@testable import Mirage

@Test func readsTheBluetoothReport() throws {
    let json = """
    {"SPBluetoothDataType":[{
      "controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[{"Sample Buds":{"device_address":"AA:00:00:00:00:01","device_minorType":"Headphones",
        "device_batteryLevelCase":"20%","device_batteryLevelLeft":"82%","device_batteryLevelRight":"79%"}}],
      "device_not_connected":[
        {"Sample Phone":{"device_address":"AA:00:00:00:00:02"}},
        {"Sample Keys":{"device_address":"AA:00:00:00:00:03","device_minorType":"Keyboard","device_batteryLevelMain":"41%"}},
        {"Sample Buds":{"device_address":"AA:00:00:00:00:01","device_minorType":"Headphones"}},
        {"No address":{}}]}]}
    """
    let devices = try #require(Bluetooth.devices(in: Data(json.utf8)))
    #expect(devices.map(\.name) == ["Sample Buds", "Sample Keys", "Sample Phone"])
    #expect(devices.map(\.isConnected) == [true, false, false])
    #expect(devices.map(\.battery) == [79, 41, nil])
    // Bluetooth off, or a report cut short
    #expect(Bluetooth.devices(in: Data(#"{"SPBluetoothDataType":[{}]}"#.utf8)) == [])
    #expect(Bluetooth.devices(in: Data("{".utf8)) == nil)
}

@Test func offersKnownNetworksInRange() {
    let known = "Preferred networks on en0:\n\tHome\n\tCafé & Bar\n\tOffice\n\tOld Flat\n\tPhone\n\tLibrary\n"
    let found: [WiFi.Network] = [("Neighbour", -40), ("Office", -70), ("Home", -50), ("Café & Bar", -60), ("Office", -45), ("Phone", -80), ("Library", -85), ("Old Flat", -90)]
        .map { WiFi.Network(name: $0.0, signal: $0.1) }
    #expect(WiFi.nearby(found, known: known, current: "Home") == ["Office", "Café & Bar", "Phone", "Library"])
    #expect(WiFi.nearby([], known: known, current: nil).isEmpty)
}

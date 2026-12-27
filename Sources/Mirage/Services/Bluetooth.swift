import CoreBluetooth
import IOBluetooth
import Observation

/// Bluetooth's state. macOS asks for permission the first time an app looks at it, so nothing is read until you have
/// opened the Bluetooth dropdown once.
@Observable final class Bluetooth: NSObject {
    struct Device: Identifiable, Equatable, Sendable {
        /// Its Bluetooth address
        let id: String
        let name: String
        /// "Headphones", "Keyboard", …
        let kind: String?
        let isConnected: Bool
        /// Percent. For earbuds, the lower one.
        let battery: Int?
    }

    private(set) var isOn = true
    private(set) var isAllowed = true
    /// Connected ones first, then headphones, keyboards and the like, then phones and watches.
    private(set) var devices: [Device] = []
    /// The devices that are connecting or disconnecting.
    private(set) var busy: Set<String> = []
    private(set) var failed: String?
    var hasConnection: Bool { devices.contains(where: \.isConnected) }

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var isRegistered = false

    override init() {
        super.init()
        if CBManager.authorization == .allowedAlways { start() }
    }

    /// Keeps the list fresh for as long as the dropdown is open.
    func watch() async {
        start()
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func start() {
        guard central == nil else { return }
        // This is what makes macOS ask. It also says when Bluetooth is switched on or off.
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func setOn(_ on: Bool) {
        guard isAllowed, let setPower = Self.setPower else { return Settings.open("com.apple.BluetoothSettings") }
        isOn = on
        setPower(on ? 1 : 0)
    }

    /// Connects or disconnects a device.
    func toggle(_ device: Device) {
        guard !busy.contains(device.id), let target = IOBluetoothDevice(addressString: device.id) else { return }
        failed = nil
        busy.insert(device.id)
        if device.isConnected {
            target.closeConnection()
        } else if target.openConnection(self) != kIOReturnSuccess {
            return finish(device.id, isFailed: true)
        }
        // The answer comes as a notification. If none does, the row stops waiting.
        Task {
            try? await Task.sleep(for: .seconds(15))
            if busy.contains(device.id) { finish(device.id, isFailed: !device.isConnected) }
        }
    }

    // IOBluetooth calls these three on a queue of its own, so they must not be tied to the main thread: Swift would stop
    // the app. They only pass the device's address on.

    /// The answer to `openConnection`.
    @objc private nonisolated func connectionComplete(_ device: IOBluetoothDevice, status: IOReturn) {
        let id = Self.id(device), isFailed = status != kIOReturnSuccess
        Task { @MainActor in finish(id, isFailed: isFailed) }
    }

    @objc private nonisolated func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        let id = Self.id(device)
        Task { @MainActor in finish(id, isFailed: false) }
    }

    @objc private nonisolated func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        let id = Self.id(device)
        Task { @MainActor in finish(id, isFailed: false) }
    }

    private func finish(_ id: String, isFailed: Bool) {
        Task {
            await refresh()
            busy.remove(id)
            guard isFailed else { return }
            failed = id
            try? await Task.sleep(for: .seconds(4))
            if failed == id { failed = nil }
        }
    }

    private func refresh() async {
        guard isAllowed else { return }
        // The only source with battery levels. It takes about 0.2 s.
        let report = await Shell.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
        guard let devices = Self.devices(in: report.output), devices != self.devices else { return }
        self.devices = devices
    }

    /// "aa-bb-…" → "AA:BB:…", as in the report
    private nonisolated static func id(_ device: IOBluetoothDevice) -> String {
        (device.addressString ?? "").uppercased().replacing("-", with: ":")
    }

    /// The call behind the switch in System Settings. macOS has no public one.
    private static let setPower: (@convention(c) (Int32) -> Void)? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(everywhere, "IOBluetoothPreferenceSetControllerPowerState").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) }
    }()
}

extension Bluetooth: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        isAllowed = central.state != .unauthorized
        guard isAllowed, central.state != .unknown, central.state != .resetting else { return }
        isOn = central.state == .poweredOn
        if !isRegistered {
            isRegistered = true
            IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        }
        Task { await refresh() }
    }
}

// MARK: system_profiler's report

extension Bluetooth {
    private nonisolated struct Report: Decodable {
        struct Controller: Decodable {
            let device_connected: [[String: Info]]?
            let device_not_connected: [[String: Info]]?
        }
        struct Info: Decodable {
            let device_address: String?
            let device_minorType: String?
            let device_batteryLevelMain: String?
            let device_batteryLevelLeft: String?
            let device_batteryLevelRight: String?
        }
        let SPBluetoothDataType: [Controller]
    }

    /// The paired devices in a report, in display order.
    nonisolated static func devices(in report: Data) -> [Device]? {
        guard let controller = (try? JSONDecoder().decode(Report.self, from: report))?.SPBluetoothDataType.first else { return nil }
        var devices: [Device] = []
        for (list, isConnected) in [(controller.device_connected, true), (controller.device_not_connected, false)] {
            for (name, info) in (list ?? []).flatMap({ $0 }) {
                guard let id = info.device_address, !devices.contains(where: { $0.id == id }) else { continue }
                func percent(_ text: String?) -> Int? { text.flatMap { Int($0.filter(\.isNumber)) } }
                let buds = [info.device_batteryLevelLeft, info.device_batteryLevelRight].compactMap(percent)
                devices.append(Device(
                    id: id, name: name, kind: info.device_minorType, isConnected: isConnected,
                    battery: percent(info.device_batteryLevelMain) ?? buds.min()))
            }
        }
        // Sorted in three groups. Within a group, the report's order stays.
        return [0, 1, 2].flatMap { rank in devices.filter { $0.rank == rank } }
    }
}

nonisolated extension Bluetooth.Device {
    /// Devices a Mac usually connects to come before phones, watches and heart-rate straps.
    fileprivate var rank: Int {
        let desk = ["Headphones", "Headset", "Keyboard", "Mouse", "Trackpad", "Speaker", "Gamepad", "Joystick"]
        return isConnected ? 0 : desk.contains(kind ?? "") ? 1 : 2
    }

    var symbol: String {
        let byName: [(String, String)] = [
            ("airpods max", "airpods.max"), ("airpods pro", "airpods.pro"), ("pods", "airpods"), ("powerbeats", "beats.powerbeatspro"),
            ("beats fit", "beats.fitpro"), ("beats", "beats.headphones"), ("iphone", "iphone"), ("ipad", "ipad"), ("watch", "applewatch"),
            ("forerunner", "applewatch"), ("fenix", "applewatch"), ("hrm", "heart.fill"), ("controller", "gamecontroller.fill"),
        ]
        let byKind = [
            "Keyboard": "keyboard.fill", "Mouse": "magicmouse.fill", "Trackpad": "rectangle.and.hand.point.up.left.fill",
            "Headphones": "headphones", "Headset": "headphones", "Speaker": "hifispeaker.fill",
            "Gamepad": "gamecontroller.fill", "Joystick": "gamecontroller.fill",
        ]
        let name = name.lowercased()
        return byName.first { name.contains($0.0) }?.1 ?? byKind[kind ?? ""] ?? "wave.3.right"
    }

    static func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case 88...: "battery.100percent"
        case 63..<88: "battery.75percent"
        case 38..<63: "battery.50percent"
        case 13..<38: "battery.25percent"
        default: "battery.0percent"
        }
    }
}

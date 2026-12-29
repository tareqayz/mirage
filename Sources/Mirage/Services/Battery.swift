import Foundation
import IOKit.ps
import Observation

/// The Mac's battery. macOS reports every change, so nothing is polled.
@Observable final class Battery {
    struct State: Equatable {
        var percent = 0
        var isCharging = false
        var isPluggedIn = false
        /// Minutes until full or empty, once macOS has worked it out.
        var minutes: Int?
        var watts: Int?
    }

    struct Health: Equatable {
        let capacity: String
        let cycles: Int
    }

    /// nil on a Mac without a battery
    private(set) var state: State?
    private(set) var health: Health?
    private(set) var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    init() {
        let context = Unmanaged.passUnretained(self).toOpaque() // lives as long as the app
        let changed: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let battery = Unmanaged<Battery>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { battery.read() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(changed, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
        }
        read()
    }

    private func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        let descriptions = sources.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any]
        let next = descriptions.lazy.compactMap { Self.state($0, watts: adapter?[kIOPSPowerAdapterWattsKey] as? Int) }.first
        if next != state { state = next }
    }

    nonisolated static func state(_ source: [String: Any], watts: Int?) -> State? {
        guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let level = source[kIOPSCurrentCapacityKey] as? Int, let full = source[kIOPSMaxCapacityKey] as? Int, full > 0 else { return nil }
        var state = State()
        state.percent = Int((Double(level) / Double(full) * 100).rounded())
        state.isCharging = source[kIOPSIsChargingKey] as? Bool ?? false
        state.isPluggedIn = source[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        // -1 while macOS is still working it out
        let minutes = source[state.isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
        state.minutes = minutes > 0 && (state.isCharging || !state.isPluggedIn) ? minutes : nil
        state.watts = state.isPluggedIn ? watts : nil
        return state
    }

    /// Reads the numbers from System Settings > Battery. They change so slowly that once per launch is enough.
    func readHealth() async {
        guard state != nil, health == nil else { return }
        let result = await Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"])
        health = Self.health(in: result.output)
    }

    nonisolated static func health(in report: Data) -> Health? {
        let json = try? JSONSerialization.jsonObject(with: report) as? [String: Any]
        for section in json?["SPPowerDataType"] as? [[String: Any]] ?? [] {
            if let info = section["sppower_battery_health_info"] as? [String: Any],
               let capacity = info["sppower_battery_health_maximum_capacity"] as? String,
               let cycles = info["sppower_battery_cycle_count"] as? Int { return Health(capacity: capacity, cycles: cycles) }
        }
        return nil
    }

    nonisolated static func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

extension Battery.State {
    var isLow: Bool { percent <= 20 && !isPluggedIn }
    var symbol: String { isCharging ? "battery.100percent.bolt" : Bluetooth.Device.batterySymbol(percent) }
}

import CoreLocation
import CoreWLAN
import Network
import Observation

/// Wi-Fi's state. macOS only gives network names to apps that may use your location, so it asks about that the first time
/// you open the Wi-Fi dropdown. Everything else works without.
@Observable final class WiFi: NSObject {
    /// The connection to the network you're on.
    struct Link: Equatable, Sendable {
        /// Nil while macOS hides it.
        let name: String?
        let band: String?
        /// Mb/s
        let rate: Int
        /// dBm
        let signal: Int
    }

    /// Whether the Mac is online over Wi-Fi.
    private(set) var isConnected = true
    private(set) var isOn = true
    private(set) var link: Link?
    private(set) var address: String?
    private(set) var router: String?
    /// Known networks in range, except the one you're on. Strongest first, four at most.
    private(set) var nearby: [String] = []
    private(set) var joining: String?
    private(set) var failed: String?
    private(set) var canSeeNames = false

    @ObservationIgnored private let monitor = NWPathMonitor(requiredInterfaceType: .wifi)
    @ObservationIgnored private var location: CLLocationManager?
    @ObservationIgnored private var interface = "en0"
    @ObservationIgnored private var scannedAt = Date.distantPast
    /// When you last used the switch. Until macOS has followed, the switch keeps showing what you chose.
    @ObservationIgnored private var switchedAt = Date.distantPast

    override init() {
        super.init()
        monitor.pathUpdateHandler = { [weak self] path in
            let isConnected = path.status == .satisfied, router = Self.router(in: path)
            MainActor.assumeIsolated {
                self?.isConnected = isConnected
                self?.router = router
            }
        }
        monitor.start(queue: .main)
    }

    /// Keeps the details fresh for as long as the dropdown is open.
    func watch() async {
        if location == nil {
            location = CLLocationManager()
            location?.delegate = self
        }
        if location?.authorizationStatus == .notDetermined { location?.requestWhenInUseAuthorization() }
        while !Task.isCancelled {
            await refresh()
            // Looking for networks takes a few seconds, so it starts from what macOS saw last.
            if canSeeNames, isOn, Date().timeIntervalSince(scannedAt) > 20 {
                await look(scan: false)
                scannedAt = Date()
                Task { await look(scan: true) }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func askForNames() {
        if location?.authorizationStatus == .notDetermined {
            location?.requestWhenInUseAuthorization()
        } else {
            Settings.open("com.apple.preference.security?Privacy_LocationServices")
        }
    }

    func setOn(_ on: Bool) {
        isOn = on
        switchedAt = Date()
        Task {
            await Self.offMain { try? CWWiFiClient.shared().interface()?.setPower(on) }
            await refresh()
        }
    }

    func join(_ name: String) {
        guard joining == nil else { return }
        joining = name
        failed = nil
        Task {
            // It takes the password from the keychain. It also reports success when it fails, and only says so in words.
            let result = await Shell.run("/usr/sbin/networksetup", ["-setairportnetwork", interface, name], timeout: 30)
            await refresh()
            joining = nil
            if result.status != 0 || result.text.contains(/not find|[Ff]ailed|[Ee]rror/) {
                failed = name
                try? await Task.sleep(for: .seconds(4))
                if failed == name { failed = nil }
            } else {
                await look(scan: false)
            }
        }
    }

    private func refresh() async {
        let (interface, isOn, link, address) = await Self.offMain {
            let interface = CWWiFiClient.shared().interface()
            return (interface?.interfaceName, interface?.powerOn() ?? false, interface.flatMap(Self.link), interface?.interfaceName.flatMap(Self.address))
        }
        self.interface = interface ?? self.interface
        if isOn == self.isOn || Date().timeIntervalSince(switchedAt) > 3 { self.isOn = isOn }
        if link != self.link { self.link = link }
        if address != self.address { self.address = address }
        let canSeeNames = location?.authorizationStatus == .authorizedAlways
        if canSeeNames != self.canSeeNames { self.canSeeNames = canSeeNames }
    }

    private func look(scan: Bool) async {
        let networks = await Self.offMain {
            guard let interface = CWWiFiClient.shared().interface() else { return [Network]() }
            let found = scan ? try? interface.scanForNetworks(withSSID: nil) : interface.cachedScanResults()
            return (found ?? []).compactMap { network in network.ssid.map { Network(name: $0, signal: network.rssiValue) } }
        }
        let known = await Shell.run("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", interface]).text
        let nearby = Self.nearby(networks, known: known, current: link?.name)
        if nearby != self.nearby { self.nearby = nearby }
    }

    // MARK: Reading

    nonisolated struct Network: Sendable {
        let name: String
        let signal: Int
    }

    /// `known` is networksetup's list: a title, then one indented name per line.
    nonisolated static func nearby(_ networks: [Network], known: String, current: String?) -> [String] {
        let known = Set(known.split(separator: "\n").dropFirst().map { $0.trimmingCharacters(in: .whitespaces) })
        var names: [String] = []
        for network in networks.sorted(by: { $0.signal > $1.signal })
        where known.contains(network.name) && network.name != current && !names.contains(network.name) {
            names.append(network.name)
        }
        return Array(names.prefix(4))
    }

    /// macOS's Wi-Fi calls can take a moment, and looking for networks takes seconds, so they run in the background.
    private nonisolated static func offMain<Value: Sendable>(_ read: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: read()) }
        }
    }

    private nonisolated static func link(of interface: CWInterface) -> Link? {
        let rate = interface.transmitRate()
        guard rate > 0 else { return nil }
        let bands: [CWChannelBand: String] = [.band2GHz: "2.4 GHz", .band5GHz: "5 GHz", .band6GHz: "6 GHz"]
        return Link(
            name: interface.ssid(), band: interface.wlanChannel().flatMap { bands[$0.channelBand] },
            rate: Int(rate), signal: interface.rssiValue())
    }

    /// The IPv4 address of a network interface, such as en0.
    private nonisolated static func address(of interface: String) -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.pointee.ifa_name) == interface else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        }
        return nil
    }

    private nonisolated static func router(in path: NWPath) -> String? {
        for case .hostPort(host: .ipv4(let address), _) in path.gateways {
            return "\(address)".split(separator: "%").first.map(String.init)
        }
        return nil
    }
}

extension WiFi: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        scannedAt = .distantPast
        Task { await refresh() }
    }
}

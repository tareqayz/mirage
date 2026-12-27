import AudioToolbox
import CoreAudio
import Observation

/// The Mac's sound output: level, mute and devices. macOS reports every change, so nothing is polled.
@Observable final class Sound {
    struct Output: Identifiable, Equatable {
        let id: AudioObjectID
        let name: String
        let symbol: String
    }

    private(set) var outputs: [Output] = []
    private(set) var current = AudioObjectID(kAudioObjectUnknown)
    private(set) var level = 0.0
    private(set) var isMuted = false
    /// False for outputs without a volume of their own, such as most displays.
    private(set) var hasLevel = false

    @ObservationIgnored private var listener: AudioObjectPropertyListenerBlock?

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    init() {
        let changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.readDevices() }
        }
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            Self.system.listen(selector, changed)
        }
        readDevices()
    }

    /// 0…1. Turning the sound up also unmutes, as the volume keys do.
    func setLevel(_ value: Double) {
        guard hasLevel else { return }
        level = min(max(value, 0), 1)
        current.write(Self.volume, scope: kAudioObjectPropertyScopeOutput, Float32(level))
        if isMuted, level > 0 { setMuted(false) }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        current.write(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, UInt32(muted ? 1 : 0))
    }

    func select(_ output: Output) {
        Self.system.write(kAudioHardwarePropertyDefaultOutputDevice, output.id)
    }

    private func readDevices() {
        let device = Self.system.read(kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown)) ?? 0
        outputs = Self.system.readList(kAudioHardwarePropertyDevices).compactMap { id in
            let scope = kAudioObjectPropertyScopeOutput
            let canPlay = id.read(kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: scope, UInt32(0)) == 1
            let isHidden = id.read(kAudioDevicePropertyIsHidden, UInt32(0)) == 1
            let transport = id.read(kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
            let isReal = transport != kAudioDeviceTransportTypeVirtual && transport != kAudioDeviceTransportTypeAggregate
            guard canPlay, !isHidden, isReal || id == device, let name = id.readName() else { return nil }
            return Output(id: id, name: name, symbol: Self.symbol(name: name, transport: transport))
        }
        if device != current {
            stopWatching(current)
            current = device
            watch(device)
        }
        readLevel()
    }

    private func readLevel() {
        let scope = kAudioObjectPropertyScopeOutput
        let value = current.read(Self.volume, scope: scope, Float32(0))
        hasLevel = value != nil && current.canWrite(Self.volume, scope: scope)
        // The hardware rounds the level. Ignore that, or the slider would twitch while you drag it.
        if let value, abs(Double(value) - level) > 0.011 { level = Double(value) }
        isMuted = current.read(kAudioDevicePropertyMute, scope: scope, UInt32(0)) == 1
    }

    private static let watched = [volume, kAudioDevicePropertyMute]

    private func watch(_ device: AudioObjectID) {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.readLevel() }
        }
        listener = block
        for selector in Self.watched { device.listen(selector, scope: kAudioObjectPropertyScopeOutput, block) }
    }

    private func stopWatching(_ device: AudioObjectID) {
        guard let listener, device != kAudioObjectUnknown else { return }
        for selector in Self.watched { device.stopListening(selector, scope: kAudioObjectPropertyScopeOutput, listener) }
    }

    // MARK: Symbols

    var symbol: String { Self.symbol(level: level, isMuted: isMuted) }

    nonisolated static func symbol(level: Double, isMuted: Bool) -> String {
        switch level {
        case _ where isMuted, ..<0.01: "speaker.slash.fill"
        case ..<0.3: "speaker.wave.1.fill"
        case ..<0.6: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    nonisolated static func symbol(name: String, transport: UInt32) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpods.max" }
        if name.contains("airpods pro") { return "airpods.pro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("beats") { return "beats.headphones" }
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeBuiltIn: return name.contains("headphone") ? "headphones" : "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "tv.fill"
        default: return name.contains("display") ? "display" : "hifispeaker.fill"
        }
    }
}

// MARK: - CoreAudio properties

private typealias Selector = AudioObjectPropertySelector
private typealias Scope = AudioObjectPropertyScope

private func address(_ selector: Selector, _ scope: Scope) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

private extension AudioObjectID {
    func read<Value: BitwiseCopyable>(_ selector: Selector, scope: Scope = kAudioObjectPropertyScopeGlobal, _ empty: Value) -> Value? {
        var address = address(selector, scope), value = empty, size = UInt32(MemoryLayout<Value>.size)
        guard AudioObjectHasProperty(self, &address),
              AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    func readList(_ selector: Selector) -> [AudioObjectID] {
        var address = address(selector, kAudioObjectPropertyScopeGlobal), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &list) == noErr else { return [] }
        return list
    }

    func readName() -> String? {
        var address = address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)
        var name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    func canWrite(_ selector: Selector, scope: Scope) -> Bool {
        var address = address(selector, scope), answer = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(self, &address, &answer) == noErr && answer.boolValue
    }

    func write<Value: BitwiseCopyable>(_ selector: Selector, scope: Scope = kAudioObjectPropertyScopeGlobal, _ value: Value) {
        var address = address(selector, scope), value = value
        AudioObjectSetPropertyData(self, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
    }

    func listen(_ selector: Selector, scope: Scope = kAudioObjectPropertyScopeGlobal, _ block: @escaping AudioObjectPropertyListenerBlock) {
        var address = address(selector, scope)
        AudioObjectAddPropertyListenerBlock(self, &address, .main, block)
    }

    func stopListening(_ selector: Selector, scope: Scope, _ block: @escaping AudioObjectPropertyListenerBlock) {
        var address = address(selector, scope)
        AudioObjectRemovePropertyListenerBlock(self, &address, .main, block)
    }
}

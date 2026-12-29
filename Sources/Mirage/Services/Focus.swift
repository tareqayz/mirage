import AppKit
import Observation

/// The Mac's Focus: which one is on, and switching it. Both go through `Helper`.
@Observable final class Focus {
    nonisolated struct Mode: Identifiable, Equatable, Codable, Sendable {
        let id: String
        let name: String
        let symbol: String

        static let doNotDisturb = Mode(id: "com.apple.donotdisturb.mode.default", name: "Do Not Disturb", symbol: "moon.fill")
        /// macOS shows your own list only to apps with Full Disk Access. Without that, these are Apple's.
        static let standard = [
            doNotDisturb,
            Mode(id: "com.apple.focus.work", name: "Work", symbol: "briefcase.fill"),
            Mode(id: "com.apple.focus.personal-time", name: "Personal", symbol: "person.fill"),
            Mode(id: "com.apple.focus.reading", name: "Reading", symbol: "book.closed.fill"),
            Mode(id: "com.apple.sleep.sleep-mode", name: "Sleep", symbol: "bed.double.fill"),
        ]
    }

    private(set) var modes = Mode.standard
    /// The name of the Focus that's on
    private(set) var current: String?
    private(set) var busy: String?
    private(set) var failed: String?
    /// When Mirage switches the Focus off again
    private(set) var endsAt: Date? { didSet { UserDefaults.standard.set(endsAt, forKey: "focusEndsAt") } }
    private(set) var isInstalling = false
    let helper: Helper
    @ObservationIgnored private var changes: FileChanges?
    @ObservationIgnored private var lastRead = Date.distantPast
    @ObservationIgnored private var ending: Task<Void, Never>?

    private static let folder = URL.homeDirectory.appending(path: "Library/DoNotDisturb/DB")

    init(_ helper: Helper) {
        self.helper = helper
        endsAt = UserDefaults.standard.object(forKey: "focusEndsAt") as? Date
        readModes()
        // Full Disk Access also shows every change at once.
        if (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) != nil {
            changes = FileChanges([Self.folder]) { [weak self] in Task { await self?.refresh() } }
        }
        Task {
            await helper.check()
            await refresh()
        }
    }

    var currentMode: Mode? { current.map { name in modes.first { $0.name == name } ?? Mode(id: "", name: name, symbol: "moon.fill") } }

    /// Every minute: ends a Focus whose time is up, and looks every five minutes whether you changed it elsewhere.
    func tick() {
        if let endsAt, endsAt <= Date() {
            guard ending == nil else { return }
            ending = Task {
                if let mode = currentMode { await set(mode, false) } else { self.endsAt = nil }
                ending = nil
            }
        } else if Date().timeIntervalSince(lastRead) > 290 {
            Task { await refresh() }
        }
    }

    func refresh() async {
        guard busy == nil else { return }
        readModes()
        lastRead = Date()
        guard let answer = await helper.run("focus?"), busy == nil else { return }
        current = answer.isEmpty ? nil : answer
        if current == nil { endsAt = nil }
    }

    func toggle(_ mode: Mode) { Task { await set(mode, current != mode.name) } }

    private func set(_ mode: Mode, _ isOn: Bool) async {
        guard busy == nil, helper.isInstalled else { return }
        busy = mode.id
        failed = nil
        let done = await helper.run("\(isOn ? "on" : "off"):\(mode.id)") != nil
        busy = nil
        endsAt = nil
        await refresh()
        // A Focus you haven't set up on this Mac doesn't come on.
        if !done || (current == mode.name) != isOn { failed = mode.id }
    }

    func end(after hours: Int?) { endsAt = hours.map { Date().addingTimeInterval(Double($0) * 3600) } }

    func install() {
        guard !isInstalling else { return }
        isInstalling = true
        Task {
            if await helper.install(modes) { await refresh() }
            isInstalling = false
        }
    }

    private func readModes() {
        guard let data = try? Data(contentsOf: Self.folder.appending(path: "ModeConfigurations.json")),
              let modes = Self.modes(in: data), !modes.isEmpty, modes != self.modes else { return }
        self.modes = modes
    }

    nonisolated static func modes(in data: Data) -> [Mode]? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let entries = (json?["data"] as? [[String: Any]])?.first?["modeConfigurations"] as? [String: [String: Any]] else { return nil }
        return entries.compactMap { id, entry in
            guard let mode = entry["mode"] as? [String: Any], let name = mode["name"] as? String else { return nil }
            return Mode(id: mode["modeIdentifier"] as? String ?? id, name: name, symbol: mode["symbolImageName"] as? String ?? "moon.fill")
        }
        .sorted { a, b in
            if (a.id == Mode.doNotDisturb.id) != (b.id == Mode.doNotDisturb.id) { return a.id == Mode.doNotDisturb.id }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

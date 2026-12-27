import AppKit
import Observation

/// The time, updated on the minute and whenever the Mac wakes or its clock or time zone changes.
@Observable final class Clock {
    private(set) var now = Date()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored var onTick: (() -> Void)?

    init() {
        let changes: [(NotificationCenter, Notification.Name)] = [
            (.default, .NSSystemClockDidChange), (.default, .NSSystemTimeZoneDidChange),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
        ]
        for (center, name) in changes {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
        tick()
    }

    private func tick() {
        now = Date()
        onTick?()
        timer?.invalidate()
        let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
        let timer = Timer(fire: minute, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

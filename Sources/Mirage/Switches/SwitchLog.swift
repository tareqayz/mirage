import Foundation

/// ~/Library/Logs/Mirage/switches.log: one line per surprise switch.
nonisolated enum SwitchLog {
    static let file = URL.libraryDirectory.appending(path: "Logs/Mirage/switches.log")

    static func write(_ surprise: Surprises.Surprise, at date: Date, _ intent: Intent, _ time: Double) async {
        let line = line(surprise, at: date, intent, time, askedBy: await asker(of: surprise.app)) + "\n"
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    /// "2026-12-24 10:52:03  1 → 4  Figma  asked by ChatGPT  (last click 34 s, last modifier key 12 s before)"
    static func line(_ surprise: Surprises.Surprise, at date: Date, _ intent: Intent, _ time: Double, askedBy asker: String?) -> String {
        func ago(_ moment: Double) -> String { moment.isFinite ? "\(Int((time - moment).rounded())) s" : "never" }
        let day = date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        return [
            day, "\(surprise.from) → \(surprise.to)", surprise.app, asker.map { "asked by \($0)" },
            "(last click \(ago(intent.click)), last modifier key \(ago(intent.modifier)) before)",
        ].compactMap(\.self).joined(separator: "  ")
    }

    /// Who asked macOS to bring the app to the front, according to its log. That's what the bundled who-switched tool reads.
    private static func asker(of app: String) async -> String? {
        guard let tool = Bundle.main.path(forResource: "who-switched", ofType: nil) else { return nil }
        return asker(of: app, in: await Shell.run(tool, ["1"]).text)
    }

    /// who-switched prints a table: time (14 characters), app (24), asked by (24), last key.
    static func asker(of app: String, in table: String) -> String? {
        for line in table.split(separator: "\n").reversed() where line.count > 38 {
            let columns = Array(line), name = String(columns[14..<38]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, app.hasPrefix(name) || name.hasPrefix(app) else { continue }
            return String(columns[38..<min(62, columns.count)]).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

import Darwin
import Foundation
import SQLite3

/// What Claude Code and Codex write down about their sessions. Mirage only reads these files, and only the state, title
/// and times. Neither format is documented, so an update can change them; the session then just doesn't show.
nonisolated enum AgentFiles {
    typealias Session = Agents.Session
    static let claude = URL.homeDirectory.appending(path: ".claude/sessions")
    static let codex = URL.homeDirectory.appending(path: ".codex")
    static var folders: [URL] {
        [claude, codex.appending(path: "sessions")].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Those that need you first, then the working ones, each with the latest at the top.
    static func sessions() -> [Session] {
        (claudeSessions() + codexSessions()).sorted {
            $0.state == $1.state ? ($0.since, $0.id) > ($1.since, $1.id) : $0.state.rawValue < $1.state.rawValue
        }
    }

    // MARK: Claude Code: one small JSON file per running session

    private static func claudeSessions() -> [Session] {
        let files = (try? FileManager.default.contentsOfDirectory(at: claude, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let data = try? Data(contentsOf: file), let session = claudeSession(data), let pid = session.pid,
                  // After a crash the file stays behind, and its number can go to another process.
                  let process = process(pid), process.startedAt <= session.since.addingTimeInterval(5) else { return nil }
            return session
        }
    }

    static func claudeSession(_ data: Data) -> Session? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = json["pid"] as? Int32, let id = json["sessionId"] as? String, let status = json["status"] as? String else { return nil }
        let state: Session.State = switch status {
        case "waiting": .needsYou
        case "idle": .idle
        default: .working
        }
        let since = (json["statusUpdatedAt"] ?? json["startedAt"]) as? Double ?? 0
        let folder = (json["cwd"] as? String).map { URL(filePath: $0).lastPathComponent }
        let reason = (json["waitingFor"] as? String).map { $0 == "permission prompt" ? "Needs your approval" : $0.prefix(1).uppercased() + $0.dropFirst() }
        return Session(id: "claude.\(id)", icon: "Claude", product: "Claude Code", title: json["name"] as? String ?? folder ?? "Session",
                       state: state, reason: state == .needsYou ? reason : nil, since: Date(timeIntervalSince1970: since / 1000), pid: pid)
    }

    // MARK: Codex: a database of threads, and a log per thread that says when a task starts and ends

    private static func codexSessions(now: Date = Date()) -> [Session] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: codex.path)) ?? []
        let versions = names.compactMap { name in name.wholeMatch(of: /state_(\d+)\.sqlite/).flatMap { Int($0.1) } }
        guard let version = versions.max() else { return [] }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(codex.appending(path: "state_\(version).sqlite").path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        sqlite3_busy_timeout(database, 200)
        // Threads from the last three hours. "other" sub-agents are Codex checking itself.
        let query = """
        SELECT id, rollout_path, COALESCE(NULLIF(name, ''), title), agent_nickname FROM threads
        WHERE archived = 0 AND updated_at > ? AND source NOT LIKE '%"other"%' ORDER BY updated_at DESC LIMIT 12
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int64(statement, 1, Int64(now.timeIntervalSince1970) - 3 * 3600)
        func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
        var sessions: [Session] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = text(0), let path = text(1), let (isWorking, since) = codexTask(in: tail(of: path)) else { continue }
            let written = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate]) as? Date ?? .distantPast
            // A log that has been silent for this long belongs to a task that was cut off.
            let state: Session.State = isWorking && now.timeIntervalSince(written) < 15 * 60 ? .working : .idle
            let title = text(2)?.split(separator: "\n").first.map(String.init) ?? "Task"
            let product = text(3).map { "Codex · \($0)" } ?? "Codex"
            sessions.append(Session(id: "codex.\(id)", icon: "ChatGPT", product: product, title: title, state: state, since: since, app: "com.openai.codex"))
        }
        return sessions
    }

    /// Whether the last task in the log is still running, and since when it is running or done.
    static func codexTask(in log: String) -> (isWorking: Bool, since: Date)? {
        for line in log.split(separator: "\n").reversed() where line.prefix(200).contains("\"event_msg\"") {
            guard line.prefix(300).contains(/task_started|task_complete|turn_aborted/),
                  let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = (json["payload"] as? [String: Any])?["type"] as? String,
                  let time = (json["timestamp"] as? String).flatMap({ try? Date($0, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) })
            else { continue }
            if ["task_started", "task_complete", "turn_aborted"].contains(type) { return (type == "task_started", time) }
        }
        return nil
    }

    /// The end of a log. In a long task the start can be further back, so this reads more until it finds one.
    private static func tail(of path: String) -> String {
        guard let file = FileHandle(forReadingAtPath: path), let size = try? file.seekToEnd() else { return "" }
        defer { try? file.close() }
        var text = ""
        for length in [UInt64(128 << 10), 1 << 20, 8 << 20] {
            try? file.seek(toOffset: size > length ? size - length : 0)
            text = String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
            if size <= length || codexTask(in: text) != nil { break }
        }
        return text
    }

    // MARK: Processes

    static func process(_ pid: Int32) -> (parent: Int32, startedAt: Date, tty: String?)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        // Terminals start their shells through `login`, which belongs to root; only sysctl tells about that one.
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size {
            let tty = info.e_tdev == UInt32.max ? nil : devname(dev_t(bitPattern: info.e_tdev), S_IFCHR).map { "/dev/" + String(cString: $0) }
            return (Int32(info.pbi_ppid), Date(timeIntervalSince1970: Double(info.pbi_start_tvsec)), tty)
        }
        var process = kinfo_proc(), length = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &process, &length, nil, 0) == 0, length > 0 else { return nil }
        return (process.kp_eproc.e_ppid, Date(timeIntervalSince1970: Double(process.kp_proc.p_starttime.tv_sec)), nil)
    }
}

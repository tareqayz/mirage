import Foundation

/// Talks to AeroSpace through its command-line tool.
nonisolated enum AeroSpace {
    static let path = "/opt/homebrew/bin/aerospace"

    struct Window: Decodable, Equatable, Sendable {
        let id: Int
        let workspace: String
        let app: String
        let bundleID: String?

        enum CodingKeys: String, CodingKey {
            case id = "window-id", workspace, app = "app-name", bundleID = "app-bundle-id"
        }
    }

    /// A line of `aerospace subscribe`. On connecting, AeroSpace first sends the current state.
    enum Event: Equatable, Sendable {
        case workspace(String, previous: String?)
        case focus(window: Int?, workspace: String?)
        case windowDetected(app: String?, workspace: String?)
        case shortcut(String)
        case other(String)

        init?(line: Data) {
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let name = json["_event"] as? String else { return nil }
            let workspace = json["workspace"] as? String
            switch name {
            case "focused-workspace-changed":
                guard let workspace else { return nil }
                self = .workspace(workspace, previous: json["prevWorkspace"] as? String)
            case "focus-changed": self = .focus(window: json["windowId"] as? Int, workspace: workspace)
            case "window-detected": self = .windowDetected(app: json["appName"] as? String, workspace: workspace)
            case "binding-triggered": self = .shortcut(json["binding"] as? String ?? "")
            default: self = .other(name)
            }
        }
    }

    static func windows() async -> [Window]? {
        let format = "%{window-id}%{workspace}%{app-name}%{app-bundle-id}"
        let result = await Shell.run(path, ["list-windows", "--all", "--json", "--format", format], timeout: 5)
        return result.status == 0 ? try? JSONDecoder().decode([Window].self, from: result.output) : nil
    }

    /// Every workspace, in AeroSpace's order.
    static func workspaces() async -> [String]? {
        let result = await Shell.run(path, ["list-workspaces", "--all"], timeout: 5)
        return result.status == 0 ? result.text.split(separator: "\n").map(String.init) : nil
    }

    static func go(to workspace: String) {
        Task { await Shell.run(path, ["workspace", workspace], timeout: 5) }
    }

    /// Live events. When AeroSpace isn't running or restarts, this keeps trying to connect.
    static func events() -> AsyncStream<Event> {
        AsyncStream { continuation in
            let task = Task.detached {
                var wait = 1.0
                while !Task.isCancelled {
                    let process = Process(), pipe = Pipe()
                    process.executableURL = URL(filePath: path)
                    process.arguments = ["subscribe", "--all"]
                    process.standardOutput = pipe
                    process.standardError = FileHandle.nullDevice
                    process.standardInput = FileHandle.nullDevice
                    if (try? process.run()) != nil {
                        await withTaskCancellationHandler {
                            do {
                                for try await line in pipe.fileHandleForReading.bytes.lines {
                                    wait = 1
                                    if let event = Event(line: Data(line.utf8)) { continuation.yield(event) }
                                }
                            } catch {}
                        } onCancel: { process.terminate() }
                    }
                    try? await Task.sleep(for: .seconds(wait))
                    wait = min(wait * 2, 15)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

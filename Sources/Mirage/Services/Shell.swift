import Foundation

/// Runs command-line tools in the background.
nonisolated enum Shell {
    struct Result: Sendable {
        let status: Int32
        let output: Data
        var text: String { String(decoding: output, as: UTF8.self) }
    }

    /// Runs `path` and returns what it printed. A tool that hangs is stopped after `timeout` seconds.
    @discardableResult
    static func run(_ path: String, _ arguments: [String] = [], timeout: TimeInterval = 15) async -> Result {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), pipe = Pipe()
                process.executableURL = URL(filePath: path)
                process.arguments = arguments
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do { try process.run() } catch {
                    return continuation.resume(returning: Result(status: -1, output: Data()))
                }
                let stop = DispatchWorkItem { [process] in process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
                let output = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                stop.cancel()
                continuation.resume(returning: Result(status: process.terminationStatus, output: output))
            }
        }
    }
}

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

    /// The lines a running tool prints, as they come. `FileHandle.bytes` would do the same, but it reads every file in the
    /// app one after the other, so a tool that has nothing to say holds up all the others.
    static func lines(of file: FileHandle) -> AsyncStream<Data> {
        AsyncStream { continuation in
            Thread.detachNewThread {
                var rest = Data()
                while true {
                    let data = file.availableData // waits for the next output; empty at the end
                    guard !data.isEmpty else { break }
                    rest.append(data)
                    while let end = rest.firstIndex(of: 10) {
                        continuation.yield(Data(rest[rest.startIndex..<end]))
                        rest = Data(rest[(end + 1)...])
                    }
                }
                if !rest.isEmpty { continuation.yield(rest) }
                continuation.finish()
            }
        }
    }
}

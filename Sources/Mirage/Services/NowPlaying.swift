import AppKit
import Observation

/// What is playing, in any app. `Support/NowPlaying` explains how Mirage gets to know. If macOS stops answering, `track`
/// stays nil and the music part of the island just doesn't show.
@Observable final class NowPlaying {
    nonisolated struct Track: Equatable, Sendable {
        var title: String
        var artist: String?
        /// Bundle identifier
        var app: String?
        var isPlaying = false
        var duration: Double?
        var elapsed = 0.0
        /// When `elapsed` was right
        var time = Date.distantPast

        func position(at now: Date) -> Double {
            let position = isPlaying ? elapsed + max(now.timeIntervalSince(time), 0) : elapsed
            return min(position, duration ?? .infinity)
        }
    }

    enum Command: Int { case playPause = 2, next = 4, previous = 5 }

    private(set) var track: Track?
    private(set) var cover: NSImage?
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var failures = 0

    func start() {
        guard let library = Bundle.main.privateFrameworksURL?.appending(path: "libNowPlaying.dylib"),
              let script = Bundle.main.url(forResource: "now-playing", withExtension: "pl"),
              FileManager.default.fileExists(atPath: library.path) else { return }
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/perl")
        process.arguments = [script.path, library.path]
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }
        self.process = process
        self.input = input.fileHandleForWriting
        // Writing to a helper that just quit must not take Mirage down with it.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let started = Date()
        Task {
            for await line in Shell.lines(of: output.fileHandleForReading) { read(line) }
            ended(after: Date().timeIntervalSince(started))
        }
    }

    func send(_ command: Command) { try? input?.write(contentsOf: Data("\(command.rawValue)\n".utf8)) }

    private func read(_ line: Data) {
        guard let update = Self.update(line) else { return }
        track = update.track
        if let artwork = update.artwork { cover = artwork.isEmpty ? nil : NSImage(data: artwork) }
        onChange?()
    }

    private func ended(after seconds: Double) {
        (process, input, track, cover) = (nil, nil, nil, nil)
        onChange?()
        failures = seconds > 60 ? 1 : failures + 1
        guard failures <= 3 else { return NSLog("Mirage can't read what is playing.") }
        Task {
            try? await Task.sleep(for: .seconds(5))
            start()
        }
    }

    /// `artwork` is nil if the cover stays as it was, and empty if there is none.
    nonisolated static func update(_ line: Data) -> (track: Track?, artwork: Data?)? {
        guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return nil }
        let artwork = (json["artwork"] as? String).map { Data(base64Encoded: $0) ?? Data() }
        guard let title = json["title"] as? String else { return (nil, artwork) }
        var track = Track(title: title)
        track.artist = (json["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        track.app = json["app"] as? String
        track.isPlaying = json["isPlaying"] as? Bool ?? false
        track.duration = (json["duration"] as? Double).flatMap { $0 > 0 ? $0 : nil }
        track.elapsed = json["elapsedtime"] as? Double ?? 0
        track.time = (json["timestamp"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .distantFuture
        return (track, artwork)
    }
}

import CoreServices
import Foundation

/// Calls `onChange` when anything in these folders changes, at most about once a second.
final class FileChanges {
    private final class Target {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    private let target: Target
    private var stream: FSEventStreamRef?

    init(_ folders: [URL], onChange: @escaping () -> Void) {
        target = Target(onChange)
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(target).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let changed: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let target = Unmanaged<Target>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { target.run() }
        }
        stream = FSEventStreamCreate(nil, changed, &context, folders.map(\.path) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                     0.8, FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    isolated deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

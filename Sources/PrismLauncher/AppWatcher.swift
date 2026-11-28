import CoreServices
import Foundation

@MainActor
final class AppWatcher {
    private var stream: FSEventStreamRef?
    private var refresh: (() -> Void)?

    func start(paths: [String], refresh: @escaping () -> Void) {
        stop()
        self.refresh = refresh
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, pointer, _, _, _, _ in
            guard let pointer else { return }
            let watcher = Unmanaged<AppWatcher>.fromOpaque(pointer).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.refresh?() }
        }
        stream = FSEventStreamCreate(nil, callback, &context, existing as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            if !FSEventStreamStart(stream) { stop() }
        }
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        refresh = nil
    }
}

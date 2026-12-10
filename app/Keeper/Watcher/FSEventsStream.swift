import Foundation
import CoreServices

final class FSEventsStream {
    struct Event: Equatable, Sendable {
        let path: String
        let flags: FSEventStreamEventFlags
    }

    enum StreamError: Error {
        case createFailed
        case startFailed
    }

    private let paths: [String]
    private let latency: CFTimeInterval
    private let queue: DispatchQueue
    private let handler: ([Event]) -> Void
    private var stream: FSEventStreamRef?
    private let stateLock = NSLock()

    init(
        paths: [String],
        latency: CFTimeInterval = 1.0,
        queue: DispatchQueue = DispatchQueue(label: "keeper.fsevents"),
        handler: @escaping ([Event]) -> Void
    ) {
        self.paths = paths
        self.latency = latency
        self.queue = queue
        self.handler = handler
    }

    deinit {
        stop()
    }

    func start() throws {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard stream == nil else { return }
        guard !paths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, eventFlags, _ in
            guard let clientCallBackInfo else { return }
            let instance = Unmanaged<FSEventsStream>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
            instance.handleCallback(numEvents: numEvents, eventPaths: eventPaths, eventFlags: eventFlags)
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let stream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        ) else {
            throw StreamError.createFailed
        }

        FSEventStreamSetDispatchQueue(stream, queue)
        if !FSEventStreamStart(stream) {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            throw StreamError.startFailed
        }
        self.stream = stream
    }

    func stop() {
        stateLock.lock()
        let stream = self.stream
        self.stream = nil
        stateLock.unlock()

        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func handleCallback(numEvents: Int, eventPaths: UnsafeMutableRawPointer, eventFlags: UnsafePointer<FSEventStreamEventFlags>) {
        guard numEvents > 0 else { return }
        // With kFSEventStreamCreateFlagUseCFTypes, eventPaths is a CFArray of CFString.
        let pathsArray = unsafeBitCast(eventPaths, to: NSArray.self)
        var events: [Event] = []
        events.reserveCapacity(numEvents)
        for index in 0..<numEvents {
            guard index < pathsArray.count, let path = pathsArray[index] as? String else { continue }
            let flag = eventFlags[index]
            events.append(Event(path: path, flags: flag))
        }
        guard !events.isEmpty else { return }
        handler(events)
    }
}

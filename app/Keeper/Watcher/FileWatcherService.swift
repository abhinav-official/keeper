import Foundation

final class FileWatcherService: @unchecked Sendable {
    enum Status: Equatable, Sendable {
        case idle
        case running
        case unavailable(String)
    }

    private let scope: WatchScope
    private let matcher: NoiseRuleMatcher
    private let sink: WatcherEventSink
    private let metadataReader: FileMetadataReading
    private let queue: DispatchQueue
    private let streamFactory: (_ paths: [String], _ queue: DispatchQueue, _ handler: @escaping ([FSEventsStream.Event]) -> Void) -> FSEventsStream
    private let policy: WatchPolicy?

    private let stateLock = NSLock()
    private var stream: FSEventsStream?
    private var previousSizesByPath: [String: Int64] = [:]
    private var _status: Status = .idle

    var status: Status {
        stateLock.lock()
        let value = _status
        stateLock.unlock()
        return value
    }

    init(
        scope: WatchScope = .levelB(),
        matcher: NoiseRuleMatcher,
        sink: WatcherEventSink,
        metadataReader: FileMetadataReading = DefaultFileMetadataReader(),
        queue: DispatchQueue = DispatchQueue(label: "keeper.watcher.service"),
        policy: WatchPolicy? = nil,
        streamFactory: @escaping (_ paths: [String], _ queue: DispatchQueue, _ handler: @escaping ([FSEventsStream.Event]) -> Void) -> FSEventsStream = { paths, queue, handler in
            FSEventsStream(paths: paths, queue: queue, handler: handler)
        }
    ) {
        self.scope = scope
        self.matcher = matcher
        self.sink = sink
        self.metadataReader = metadataReader
        self.queue = queue
        self.policy = policy
        self.streamFactory = streamFactory
    }

    convenience init(sink: WatcherEventSink, bundle: Bundle = .main) {
        let rules: NoiseRules
        do {
            rules = try NoiseRulesLoader.loadBundled(bundle: bundle)
        } catch {
            rules = NoiseRules(version: 1, rules: [])
        }
        self.init(matcher: NoiseRuleMatcher(rules: rules), sink: sink)
    }

    convenience init(scope: WatchScope = .levelB(), policy: WatchPolicy? = nil, sink: WatcherEventSink, bundle: Bundle = .main) {
        let rules: NoiseRules
        do {
            rules = try NoiseRulesLoader.loadBundled(bundle: bundle)
        } catch {
            rules = NoiseRules(version: 1, rules: [])
        }
        self.init(scope: scope, matcher: NoiseRuleMatcher(rules: rules), sink: sink, policy: policy)
    }

    func start() {
        stateLock.lock()
        if case .running = _status {
            stateLock.unlock()
            return
        }
        let roots = scope.roots
        guard !roots.isEmpty else {
            _status = .unavailable("No watch roots resolved.")
            stateLock.unlock()
            return
        }

        let stream = streamFactory(roots, queue) { [weak self] events in
            self?.handle(events: events)
        }
        self.stream = stream
        stateLock.unlock()

        do {
            try stream.start()
            stateLock.lock()
            _status = .running
            stateLock.unlock()
        } catch {
            stateLock.lock()
            self.stream = nil
            _status = .unavailable("FSEvents failed to start: \(error)")
            stateLock.unlock()
        }
    }

    func stop() {
        stateLock.lock()
        let stream = self.stream
        self.stream = nil
        _status = .idle
        stateLock.unlock()
        stream?.stop()
    }

    func handle(events: [FSEventsStream.Event], now: Date = Date()) {
        for event in events {
            handle(path: event.path, flags: event.flags, now: now)
        }
    }

    func handle(path: String, flags: FSEventStreamEventFlags, now: Date = Date()) {
        let normalizedPath = NoiseRuleMatcher.normalize(path: path)
        guard !normalizedPath.isEmpty else { return }
        if let policy, !policy.allows(path: normalizedPath) {
            return
        }

        if let rule = matcher.match(path: normalizedPath) {
            sink.receiveNoise(NoiseCount(ruleID: rule.id, ruleName: rule.name, eventTime: now))
            return
        }

        let kind = ChangeEventKind(fseventsFlags: flags)
        let sizeAfter = metadataReader.sizeBytes(at: normalizedPath)

        let previous = previousSize(for: normalizedPath)
        let sizeChange: Int64?
        if let sizeAfter, let previous {
            sizeChange = sizeAfter - previous
        } else {
            sizeChange = nil
        }
        updatePreviousSize(for: normalizedPath, sizeAfter: sizeAfter, kind: kind)

        let record = ChangeRecord(
            path: normalizedPath,
            eventTime: now,
            eventKind: kind,
            sizeBytesAfter: sizeAfter,
            sizeChange: sizeChange,
            appName: nil
        )
        sink.receive(record: record)
    }

    private func previousSize(for path: String) -> Int64? {
        stateLock.lock()
        let value = previousSizesByPath[path]
        stateLock.unlock()
        return value
    }

    private func updatePreviousSize(for path: String, sizeAfter: Int64?, kind: ChangeEventKind) {
        stateLock.lock()
        if let sizeAfter {
            previousSizesByPath[path] = sizeAfter
        } else if kind == .deleted || kind == .renamed {
            previousSizesByPath.removeValue(forKey: path)
        }
        stateLock.unlock()
    }
}

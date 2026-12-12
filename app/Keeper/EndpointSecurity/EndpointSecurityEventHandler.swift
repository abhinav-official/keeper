import Foundation

/// Handles Endpoint Security events with the S9 gate order:
/// WatchPolicy allows first, then NoiseRuleMatcher, then record.
/// Close(modified=false) is dropped (no record, no noise count).
/// Metadata only (size stat) when a record may be emitted. No file text read.
final class EndpointSecurityEventHandler: @unchecked Sendable {
    private let matcher: NoiseRuleMatcher
    private let sink: WatcherEventSink
    private let metadataReader: FileMetadataReading
    private let policy: WatchPolicy?
    private let deduper: EventDeduper
    private let now: () -> Date

    private let stateLock = NSLock()
    private var previousSizesByPath: [String: Int64] = [:]

    init(
        matcher: NoiseRuleMatcher,
        sink: WatcherEventSink,
        metadataReader: FileMetadataReading = DefaultFileMetadataReader(),
        policy: WatchPolicy? = nil,
        deduper: EventDeduper = EventDeduper(window: 1.0),
        now: @escaping () -> Date = Date.init
    ) {
        self.matcher = matcher
        self.sink = sink
        self.metadataReader = metadataReader
        self.policy = policy
        self.deduper = deduper
        self.now = now
    }

    func handle(_ event: ESEvent) {
        let normalizedPath = NoiseRuleMatcher.normalize(path: event.path)
        guard !normalizedPath.isEmpty else { return }

        // Explicit S9 rule: close with modified=false is dropped (no record, no noise count).
        if case .close(let modified) = event.action, modified == false {
            return
        }

        // Gate order (S9 plan): policy allows first.
        if let policy, !policy.allows(path: normalizedPath) {
            return
        }

        // Then noise rule matcher (noise count only).
        if let rule = matcher.match(path: normalizedPath) {
            sink.receiveNoise(NoiseCount(ruleID: rule.id, ruleName: rule.name, eventTime: event.eventTime))
            return
        }

        let sizeAfter: Int64?
        switch event.action {
        case .unlink:
            sizeAfter = nil
        case .create, .write, .truncate, .rename, .close:
            sizeAfter = metadataReader.sizeBytes(at: normalizedPath)
        }

        let previous = previousSize(for: normalizedPath)
        let normalizedEvent = ESEvent(action: event.action, path: normalizedPath, eventTime: event.eventTime, process: event.process)
        guard let mapped = ESEventMapper.map(normalizedEvent, sizeBytesAfter: sizeAfter, previousSizeBytes: previous) else {
            return
        }

        updatePreviousSize(for: normalizedPath, sizeAfter: mapped.record.sizeBytesAfter, kind: mapped.record.eventKind)

        guard deduper.shouldRecord(mapped.record) else {
            return
        }

        sink.receive(record: mapped.record)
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

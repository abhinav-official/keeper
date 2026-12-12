import Foundation

/// Dedupes noisy Endpoint Security event bursts (e.g. close+write+truncate for one save).
/// Window is per path+kind+appName (S9 plan pick: 1 second).
final class EventDeduper: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let path: String
        let kind: ChangeEventKind
        let appName: String?
    }

    private let window: TimeInterval
    private let lock = NSLock()
    private var lastSeenByKey: [Key: Date] = [:]

    init(window: TimeInterval = 1.0) {
        self.window = window
    }

    func shouldRecord(_ record: ChangeRecord) -> Bool {
        let key = Key(path: record.path, kind: record.eventKind, appName: record.appName)
        return shouldRecord(key: key, at: record.eventTime)
    }

    func shouldRecord(key: Key, at time: Date) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        pruneLocked(reference: time)
        if let last = lastSeenByKey[key], time.timeIntervalSince(last) < window {
            return false
        }
        lastSeenByKey[key] = time
        return true
    }

    private func pruneLocked(reference: Date) {
        // Keep map bounded; entries older than 2x window can never suppress a new event.
        let cutoff = reference.addingTimeInterval(-(window * 2))
        if lastSeenByKey.count < 256 { return }
        lastSeenByKey = lastSeenByKey.filter { $0.value >= cutoff }
    }
}

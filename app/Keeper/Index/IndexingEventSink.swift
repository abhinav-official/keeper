import Foundation

/// Forwards watcher events to the real sink and enqueues index work for user-file events.
/// Never blocks watcher; enqueue is O(1).
final class IndexingEventSink: WatcherEventSink, @unchecked Sendable {
    private let inner: WatcherEventSink
    private let indexQueue: IndexQueue

    init(inner: WatcherEventSink, indexQueue: IndexQueue) {
        self.inner = inner
        self.indexQueue = indexQueue
    }

    func receive(record: ChangeRecord) {
        inner.receive(record: record)
        // Only user-file records (not noise) reach here. Enqueue background indexing.
        indexQueue.enqueue(path: record.path, eventTime: record.eventTime, reason: "watcher")
    }

    func receiveNoise(_ noise: NoiseCount) {
        inner.receiveNoise(noise)
        // Noise paths are never indexed (D-003/D-005).
    }
}

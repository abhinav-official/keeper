import Foundation

/// Forwards watcher events to the real sink and enqueues index work for user-file events.
/// Never blocks watcher; enqueue is O(1).
final class IndexingEventSink: WatcherEventSink, @unchecked Sendable {
    private let inner: WatcherEventSink
    private let indexQueue: IndexQueue
    private let gitScanQueue: GitScanQueue?

    init(inner: WatcherEventSink, indexQueue: IndexQueue, gitScanQueue: GitScanQueue? = nil) {
        self.inner = inner
        self.indexQueue = indexQueue
        self.gitScanQueue = gitScanQueue
    }

    func receive(record: ChangeRecord) {
        inner.receive(record: record)
        // Only user-file records (not noise) reach here. Enqueue background indexing.
        indexQueue.enqueue(path: record.path, eventTime: record.eventTime, reason: "watcher")
        // S8: event-driven git repo discovery (metadata only, no .git reads/indexing).
        gitScanQueue?.enqueueFilePath(record.path)
    }

    func receiveNoise(_ noise: NoiseCount) {
        inner.receiveNoise(noise)
        // Noise paths are never indexed (D-003/D-005). .git stays noise.
    }
}

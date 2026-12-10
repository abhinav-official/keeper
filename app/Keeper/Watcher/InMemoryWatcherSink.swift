import Foundation

final class InMemoryWatcherSink: WatcherEventSink, @unchecked Sendable {
    private let lock = NSLock()
    private var _records: [ChangeRecord] = []
    private var _noiseCounts: [NoiseCount] = []

    func receive(record: ChangeRecord) {
        lock.lock()
        _records.append(record)
        lock.unlock()
    }

    func receiveNoise(_ noise: NoiseCount) {
        lock.lock()
        _noiseCounts.append(noise)
        lock.unlock()
    }

    func snapshotRecords() -> [ChangeRecord] {
        lock.lock()
        let value = _records
        lock.unlock()
        return value
    }

    func snapshotNoiseCounts() -> [NoiseCount] {
        lock.lock()
        let value = _noiseCounts
        lock.unlock()
        return value
    }

    func reset() {
        lock.lock()
        _records.removeAll()
        _noiseCounts.removeAll()
        lock.unlock()
    }
}

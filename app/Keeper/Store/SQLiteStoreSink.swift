import Foundation
import SQLite3

final class SQLiteStoreSink: WatcherEventSink, @unchecked Sendable {
    private let store: SQLiteStore
    private let queue: DispatchQueue
    private let batchLimit: Int
    private let flushInterval: TimeInterval
    private let checkpointInterval: TimeInterval
    private let backupInterval: TimeInterval

    private var pendingEvents: [EventRow] = []
    private var pendingNoise: [NoiseCountRow] = []
    private var flushTimer: DispatchSourceTimer?
    private var checkpointTimer: DispatchSourceTimer?
    private var backupTimer: DispatchSourceTimer?
    private var closed = false

    private var eventsWritten = 0
    private var noiseCountsWritten = 0
    private var lastFlushAt: Date?
    private var lastCheckpointAt: Date?
    private var lastBackupAt: Date?
    private var lastError: String?

    var underlyingStore: SQLiteStore { store }

    init(
        store: SQLiteStore,
        batchLimit: Int = 200,
        flushInterval: TimeInterval = 2,
        checkpointInterval: TimeInterval = 60,
        backupInterval: TimeInterval = 300,
        queueLabel: String = "keeper.store.sink"
    ) {
        self.store = store
        self.batchLimit = max(1, batchLimit)
        self.flushInterval = flushInterval
        self.checkpointInterval = checkpointInterval
        self.backupInterval = backupInterval
        self.queue = DispatchQueue(label: queueLabel)
    }

    convenience init(paths: StorePaths = .default(), batchLimit: Int = 200, flushInterval: TimeInterval = 2, checkpointInterval: TimeInterval = 60, backupInterval: TimeInterval = 300) throws {
        let store = SQLiteStore(paths: paths)
        try store.open()
        self.init(store: store, batchLimit: batchLimit, flushInterval: flushInterval, checkpointInterval: checkpointInterval, backupInterval: backupInterval)
        startTimers()
    }

    func startTimers() {
        queue.sync {
            guard !closed else { return }
            startFlushTimerLocked()
            startCheckpointTimerLocked()
            startBackupTimerLocked()
        }
    }

    func receive(record: ChangeRecord) {
        let row = StoreRow.eventRow(from: record)
        queue.async {
            guard !self.closed else { return }
            self.pendingEvents.append(row)
            if self.pendingEvents.count + self.pendingNoise.count >= self.batchLimit {
                self.flushLocked()
            }
        }
    }

    func receiveNoise(_ noise: NoiseCount) {
        let row = StoreRow.noiseRow(from: noise)
        queue.async {
            guard !self.closed else { return }
            self.pendingNoise.append(row)
            if self.pendingEvents.count + self.pendingNoise.count >= self.batchLimit {
                self.flushLocked()
            }
        }
    }

    func flush() throws {
        try queue.sync {
            try flushLockedThrowing()
        }
    }

    func checkpoint() throws {
        try queue.sync {
            try checkpointLocked(mode: SQLITE_CHECKPOINT_PASSIVE)
        }
    }

    func backupNow() throws {
        try queue.sync {
            try checkpointLocked(mode: SQLITE_CHECKPOINT_PASSIVE)
            try backupLocked()
        }
    }

    func close() throws {
        try queue.sync {
            guard !closed else { return }
            stopTimersLocked()
            do {
                try flushLockedThrowing()
            } catch {
                lastError = String(describing: error)
                // Continue with best-effort checkpoint/backup/close.
            }
            do {
                try checkpointLocked(mode: SQLITE_CHECKPOINT_TRUNCATE)
            } catch {
                lastError = String(describing: error)
            }
            do {
                try backupLocked()
            } catch {
                lastError = String(describing: error)
            }
            store.close()
            closed = true
        }
    }

    func status() -> StoreStatus {
        queue.sync {
            StoreStatus(
                databasePath: store.paths.databaseURL.path,
                backupPath: store.paths.backupURL.path,
                isOpen: !closed && store.isOpen,
                isWALMode: (try? store.journalMode().lowercased() == "wal") ?? false,
                pendingEventCount: pendingEvents.count,
                pendingNoiseCount: pendingNoise.count,
                eventsWritten: eventsWritten,
                noiseCountsWritten: noiseCountsWritten,
                lastFlushAt: lastFlushAt,
                lastCheckpointAt: lastCheckpointAt,
                lastBackupAt: lastBackupAt,
                lastError: lastError
            )
        }
    }

    // MARK: - Locked (queue only)

    private func flushLocked() {
        do {
            try flushLockedThrowing()
        } catch {
            lastError = String(describing: error)
        }
    }

    private func flushLockedThrowing() throws {
        guard !closed else { return }
        guard !pendingEvents.isEmpty || !pendingNoise.isEmpty else { return }
        let events = pendingEvents
        let noise = pendingNoise
        try store.insertBatch(events: events, noiseCounts: noise)
        eventsWritten += events.count
        noiseCountsWritten += noise.count
        pendingEvents.removeAll(keepingCapacity: true)
        pendingNoise.removeAll(keepingCapacity: true)
        lastFlushAt = Date()
    }

    private func checkpointLocked(mode: Int32) throws {
        guard !closed else { return }
        try store.checkpoint(mode: mode)
        lastCheckpointAt = Date()
    }

    private func backupLocked() throws {
        guard !closed else { return }
        try store.backup()
        lastBackupAt = Date()
    }

    private func startFlushTimerLocked() {
        guard flushInterval > 0 else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + flushInterval, repeating: flushInterval)
        timer.setEventHandler { [weak self] in
            self?.flushLocked()
        }
        flushTimer = timer
        timer.resume()
    }

    private func startCheckpointTimerLocked() {
        guard checkpointInterval > 0 else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + checkpointInterval, repeating: checkpointInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            do {
                try self.checkpointLocked(mode: SQLITE_CHECKPOINT_PASSIVE)
            } catch {
                self.lastError = String(describing: error)
            }
        }
        checkpointTimer = timer
        timer.resume()
    }

    private func startBackupTimerLocked() {
        guard backupInterval > 0 else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + backupInterval, repeating: backupInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            do {
                try self.checkpointLocked(mode: SQLITE_CHECKPOINT_PASSIVE)
                try self.backupLocked()
            } catch {
                self.lastError = String(describing: error)
            }
        }
        backupTimer = timer
        timer.resume()
    }

    private func stopTimersLocked() {
        flushTimer?.cancel()
        flushTimer = nil
        checkpointTimer?.cancel()
        checkpointTimer = nil
        backupTimer?.cancel()
        backupTimer = nil
    }
}

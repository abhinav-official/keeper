import Foundation

final class IndexQueue: @unchecked Sendable {
    private let indexer: Indexer
    private let store: SQLiteStore
    private let queue: DispatchQueue
    private let policyProvider: () -> WatchPolicy

    private let stateLock = NSLock()
    private var pending: [String: IndexJob] = [:]
    private var running = false
    private var drainScheduled = false
    private var lastError: String?
    private var lastIndexedAt: Date?
    private var isStarted = false
    private var isStopped = false

    init(indexer: Indexer, store: SQLiteStore, policyProvider: @escaping () -> WatchPolicy, label: String = "keeper.index.queue") {
        self.indexer = indexer
        self.store = store
        self.policyProvider = policyProvider
        self.queue = DispatchQueue(label: label, qos: .utility)
    }

    func start() {
        stateLock.lock()
        guard !isStarted else { stateLock.unlock(); return }
        isStarted = true
        isStopped = false
        stateLock.unlock()
    }

    func stop() {
        stateLock.lock()
        isStopped = true
        isStarted = false
        pending.removeAll()
        running = false
        stateLock.unlock()
    }

    var isWorkInProgress: Bool {
        stateLock.lock()
        let value = running || !pending.isEmpty
        stateLock.unlock()
        return value
    }

    func enqueue(path: String, eventTime: Date?, reason: String = "event") {
        let normalized = PermissionPreferences.normalize(path: path)
        guard !normalized.isEmpty else { return }
        stateLock.lock()
        guard !isStopped else { stateLock.unlock(); return }
        pending[normalized] = IndexJob(path: normalized, eventTime: eventTime, reason: reason)
        scheduleDrainLocked()
        stateLock.unlock()
    }

    func enqueue(paths: [String], eventTime: Date?, reason: String) {
        for path in paths { enqueue(path: path, eventTime: eventTime, reason: reason) }
    }

    func backfillFromEvents(limit: Int = 5000) {
        queue.async { [weak self] in
            guard let self else { return }
            guard self.startedAndNotStopped() else { return }
            do {
                let paths = try self.store.distinctIndexedCandidatePaths(limit: limit)
                let policy = self.policyProvider()
                let filtered = paths.filter { policy.allows(path: $0) }
                for path in filtered {
                    self.enqueue(path: path, eventTime: nil, reason: "backfill")
                }
            } catch {
                self.setLastError(String(describing: error))
            }
        }
    }

    func drainNowForTesting() {
        let group = DispatchGroup()
        group.enter()
        queue.async { [weak self] in
            self?.drainLoop()
            group.leave()
        }
        group.wait()
    }

    func status(embedderLoaded: Bool, sqliteVecAvailable: Bool, indexStore: IndexStore) -> IndexStatusSnapshot {
        stateLock.lock()
        let queued = pending.count
        let isRunning = running
        let lastError = self.lastError
        let lastIndexedAt = self.lastIndexedAt
        stateLock.unlock()
        return IndexStatusSnapshot(
            isRunning: isRunning,
            modelLoaded: embedderLoaded,
            sqliteVecAvailable: sqliteVecAvailable,
            queuedPathCount: queued,
            indexedFileCount: (try? indexStore.indexedFileCount()) ?? 0,
            chunkCount: (try? indexStore.indexedChunkCount()) ?? 0,
            skippedCount: (try? indexStore.skippedCount()) ?? 0,
            failedCount: (try? indexStore.failedCount()) ?? 0,
            lastError: lastError,
            lastIndexedAt: lastIndexedAt
        )
    }

    // MARK: - Private

    private func scheduleDrainLocked() {
        guard isStarted, !isStopped, !drainScheduled else { return }
        drainScheduled = true
        queue.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            self.drainScheduled = false
            self.stateLock.unlock()
            self.drainLoop()
        }
    }

    private func drainLoop() {
        while true {
            stateLock.lock()
            if isStopped || !isStarted {
                running = false
                stateLock.unlock()
                return
            }
            guard let next = pending.values.first else {
                running = false
                stateLock.unlock()
                return
            }
            pending.removeValue(forKey: next.path)
            running = true
            stateLock.unlock()

            // Check policy at execution time (pause/exclude/revocation may have changed).
            let policy = policyProvider()
            if !policy.allows(path: next.path) {
                // Keep existing rows but do not index now (plan: no new indexing when blocked).
                continue
            }

            let result = indexer.index(path: next.path, eventTime: next.eventTime)
            if result == .indexed {
                stateLock.lock(); lastIndexedAt = Date(); stateLock.unlock()
            }
        }
    }

    private func startedAndNotStopped() -> Bool {
        stateLock.lock(); let ok = isStarted && !isStopped; stateLock.unlock(); return ok
    }

    private func setLastError(_ msg: String) {
        stateLock.lock(); lastError = msg; stateLock.unlock()
    }
}

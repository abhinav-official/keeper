import Foundation

final class GitScanQueue: @unchecked Sendable {
    private let coordinator: GitScanCoordinator
    private let store: SQLiteStore
    private let queue: DispatchQueue

    private let lock = NSLock()
    private var pendingRepoRoots: Set<String> = []
    private var running = false
    private var started = false
    private var stopped = false

    init(coordinator: GitScanCoordinator, store: SQLiteStore, label: String = "keeper.git.scan") {
        self.coordinator = coordinator
        self.store = store
        self.queue = DispatchQueue(label: label, qos: .utility)
    }

    func start() {
        lock.lock(); started = true; stopped = false; lock.unlock()
    }

    func stop() {
        lock.lock(); stopped = true; started = false; pendingRepoRoots.removeAll(); lock.unlock()
    }

    func enqueueFilePath(_ path: String) {
        lock.lock()
        guard started, !stopped else { lock.unlock(); return }
        // Defer actual repo detection to background queue.
        let shouldSchedule = !running
        running = true
        lock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            self.coordinator.handleFileEvent(path: path)
            self.finishOneUnitAndDrain()
            _ = shouldSchedule
        }
    }

    func backfillFromEvents(limit: Int = 5000) {
        queue.async { [weak self] in
            guard let self, self.isStarted() else { return }
            do {
                let paths = try self.store.distinctIndexedCandidatePaths(limit: limit)
                self.coordinator.backfillFromEventPaths(paths, limit: limit)
            } catch {
                NSLog("Keeper: git backfill failed")
            }
        }
    }

    func scanAllowedRoots() {
        queue.async { [weak self] in
            guard let self, self.isStarted() else { return }
            self.coordinator.scanAllowedRoots()
        }
    }

    func drainNowForTesting() {
        let group = DispatchGroup()
        group.enter()
        queue.async {
            group.leave()
        }
        group.wait()
        // Also run a no-op barrier.
        let barrier = DispatchGroup()
        barrier.enter()
        queue.async { barrier.leave() }
        barrier.wait()
    }

    private func finishOneUnitAndDrain() {
        lock.lock()
        running = false
        lock.unlock()
    }

    private func isStarted() -> Bool {
        lock.lock(); let v = started && !stopped; lock.unlock(); return v
    }
}

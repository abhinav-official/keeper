import Foundation
import AppKit

protocol SystemSnapshotStoring: Sendable {
    func insertSystemSnapshot(_ row: SystemSnapshotRow, topApps: [SystemSnapshotTopAppRow]) throws
    func fetchLatestSystemSnapshot() throws -> SystemSnapshotRecord?
    func fetchSystemSnapshots(from start: Double?, to end: Double?, limit: Int) throws -> [SystemSnapshotRecord]
    func pruneSystemSnapshots(olderThan cutoff: Double, keepLast: Int) throws -> Int
}

extension SQLiteStore: SystemSnapshotStoring {}

final class SystemSnapshotService: @unchecked Sendable {
    static let intervalSeconds: TimeInterval = 300
    static let retentionDays: TimeInterval = 30
    static let maxRows: Int = 9000

    private let capture: SystemSnapshotCapture
    private let store: any SystemSnapshotStoring
    private let queue: DispatchQueue
    private let now: () -> Date
    private let onStateChange: (@Sendable () -> Void)?
    private let queueKey = DispatchSpecificKey<UInt8>()

    private var timer: DispatchSourceTimer?
    private var baselineTicks: SystemSnapshotCPUTicks?
    private var baselineAt: Date?
    private var isActive = false
    private var wakeObserver: NSObjectProtocol?
    private var _lastErrorMessage: String?

    var lastErrorMessage: String? {
        queue.sync { _lastErrorMessage }
    }

    init(capture: SystemSnapshotCapture = SystemSnapshotCapture(),
         store: any SystemSnapshotStoring,
         queue: DispatchQueue = DispatchQueue(label: "keeper.snapshot"),
         now: @escaping () -> Date = Date.init,
         onStateChange: (@Sendable () -> Void)? = nil) {
        self.capture = capture
        self.store = store
        self.queue = queue
        self.now = now
        self.onStateChange = onStateChange
        self.queue.setSpecific(key: queueKey, value: 1)
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        timer?.cancel()
    }

    func startIfNeeded() {
        queue.sync {
            guard !isActive else { return }
            isActive = true
            installWakeObserverIfNeededLocked()
            takeBaselineLocked(at: now())
            startTimerLocked()
            NSLog("Keeper: system snapshot service started (baseline only; first row at next 5-minute tick)")
        }
    }

    func stop() {
        queue.sync {
            guard isActive || timer != nil || baselineTicks != nil else { return }
            isActive = false
            timer?.cancel()
            timer = nil
            baselineTicks = nil
            baselineAt = nil
            if let wakeObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
                self.wakeObserver = nil
            }
            NSLog("Keeper: system snapshot service stopped")
        }
    }

    func handleWake() {
        let work = {
            guard self.isActive else { return }
            // Sleep can make CPU tick deltas span sleep time; skip missed interval and reset baseline.
            self.baselineTicks = nil
            self.baselineAt = nil
            NSLog("Keeper: system snapshot baseline reset after wake")
            self.takeBaselineLocked(at: self.now())
        }
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            work()
        } else {
            queue.sync(execute: work)
        }
    }

    /// Testable tick. Captures one snapshot if a baseline exists; otherwise takes a baseline and skips.
    func tick(now tickNow: Date? = nil) {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            tickLocked(now: tickNow)
        } else {
            queue.sync { tickLocked(now: tickNow) }
        }
    }

    private func tickLocked(now tickNow: Date?) {
            guard isActive else { return }
            let tickDate = tickNow ?? now()
            guard let previousTicks = baselineTicks, let previousAt = baselineAt else {
                takeBaselineLocked(at: tickDate)
                return
            }

            let sampleSeconds = tickDate.timeIntervalSince(previousAt)
            let currentTicks: SystemSnapshotCPUTicks
            do {
                currentTicks = try capture.host.cpuTicks()
            } catch {
                _lastErrorMessage = "cpu_unavailable"
                NSLog("Keeper: system snapshot CPU read failed: \(error)")
                // Keep baseline; retry next tick.
                return
            }

            guard let cpuPercent = SystemSnapshotCapture.cpuPercent(previous: previousTicks, current: currentTicks) else {
                // Invalid delta (zero total or clock issue): no row, reset baseline.
                _lastErrorMessage = "cpu_delta_invalid"
                baselineTicks = currentTicks
                baselineAt = tickDate
                NSLog("Keeper: system snapshot CPU delta invalid; baseline reset, no row written")
                return
            }

            // Advance baseline before write attempt so next interval is measured from this sample.
            baselineTicks = currentTicks
            baselineAt = tickDate

            let result: SystemSnapshotCaptureResult
            do {
                result = try capture.capture(cpuDeltaPercent: cpuPercent, cpuSampleSeconds: sampleSeconds, capturedAt: tickDate)
            } catch {
                _lastErrorMessage = String(describing: error)
                NSLog("Keeper: system snapshot capture failed: \(error)")
                return
            }

            do {
                try store.insertSystemSnapshot(result.row, topApps: result.topApps)
                let cutoff = tickDate.addingTimeInterval(-(Self.retentionDays * 24 * 60 * 60)).timeIntervalSince1970
                _ = try? store.pruneSystemSnapshots(olderThan: cutoff, keepLast: Self.maxRows)
                _lastErrorMessage = nil
                NSLog("Keeper: system snapshot saved (cpu=\(String(format: "%.1f", result.row.cpuPercent))%% ram=\(result.row.ramUsedBytes)/\(result.row.ramTotalBytes) diskFree=\(result.row.diskAvailableBytes) topApps=\(result.topApps.count) status=\(result.row.topAppsStatus.rawValue))")
                let callback = onStateChange
                DispatchQueue.main.async {
                    callback?()
                }
            } catch {
                _lastErrorMessage = "store_write_failed"
                NSLog("Keeper: system snapshot store write failed: \(error)")
            }
    }

    func latestSnapshot() -> SystemSnapshotRecord? {
        try? store.fetchLatestSystemSnapshot()
    }

    private func installWakeObserverIfNeededLocked() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.handleWake()
        }
    }

    private func takeBaselineLocked(at date: Date) {
        do {
            baselineTicks = try capture.host.cpuTicks()
            baselineAt = date
        } catch {
            baselineTicks = nil
            baselineAt = nil
            _lastErrorMessage = "cpu_baseline_unavailable"
            NSLog("Keeper: system snapshot baseline read failed: \(error)")
        }
    }

    private func startTimerLocked() {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.intervalSeconds, repeating: Self.intervalSeconds)
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        self.timer = timer
        timer.resume()
    }
}

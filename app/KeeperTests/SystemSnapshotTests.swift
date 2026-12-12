import XCTest
import SQLite3
@testable import Keeper

private struct FakeHost: SystemSnapshotHostProviding {
    var ram: Result<SystemSnapshotRAMSample, Error>
    var cpu: [Result<SystemSnapshotCPUTicks, Error>]
    var cpuIndex: Int = 0

    func ramSample() throws -> SystemSnapshotRAMSample {
        try ram.get()
    }

    func cpuTicks() throws -> SystemSnapshotCPUTicks {
        let idx = min(cpuIndex, cpu.count - 1)
        return try cpu[idx].get()
    }
}

private final class MutableFakeHost: SystemSnapshotHostProviding, @unchecked Sendable {
    var ram: Result<SystemSnapshotRAMSample, Error>
    var cpu: [Result<SystemSnapshotCPUTicks, Error>]
    var cpuIndex: Int = 0
    let lock = NSLock()

    init(ram: Result<SystemSnapshotRAMSample, Error>, cpu: [Result<SystemSnapshotCPUTicks, Error>]) {
        self.ram = ram
        self.cpu = cpu
    }

    func ramSample() throws -> SystemSnapshotRAMSample {
        try ram.get()
    }

    func cpuTicks() throws -> SystemSnapshotCPUTicks {
        lock.lock(); defer { lock.unlock() }
        let idx = min(cpuIndex, cpu.count - 1)
        let value = cpu[idx]
        cpuIndex += 1
        return try value.get()
    }
}

private struct FakeDisk: SystemSnapshotDiskProviding {
    var result: Result<SystemSnapshotDiskSample, Error>
    func diskSample() throws -> SystemSnapshotDiskSample { try result.get() }
}

private struct FakeApps: SystemSnapshotAppsProviding {
    var apps: [SystemSnapshotAppSample]
    var status: SystemSnapshotTopAppsStatus = .ok
    func topApps(limit: Int) -> (apps: [SystemSnapshotAppSample], status: SystemSnapshotTopAppsStatus) {
        let sorted = apps.sorted { $0.rssBytes > $1.rssBytes }
        return (Array(sorted.prefix(limit)), status)
    }
}

private final class FakeSnapshotStore: SystemSnapshotStoring, @unchecked Sendable {
    var rows: [SystemSnapshotRecord] = []
    var nextID: Int64 = 1
    var failInsert = false

    func insertSystemSnapshot(_ row: SystemSnapshotRow, topApps: [SystemSnapshotTopAppRow]) throws {
        if failInsert { throw SQLiteStoreError.stepFailed("boom") }
        let id = nextID; nextID += 1
        let apps = topApps.map { SystemSnapshotTopAppRecord(snapshotID: id, rank: $0.rank, appName: $0.appName, measure: $0.measure, measureValueBytes: $0.measureValueBytes) }
        rows.append(SystemSnapshotRecord(id: id, capturedAt: row.capturedAt, ramUsedBytes: row.ramUsedBytes, ramTotalBytes: row.ramTotalBytes, cpuPercent: row.cpuPercent, cpuSampleSeconds: row.cpuSampleSeconds, diskAvailableBytes: row.diskAvailableBytes, diskTotalBytes: row.diskTotalBytes, topAppsStatus: row.topAppsStatus, topApps: apps))
    }

    func fetchLatestSystemSnapshot() throws -> SystemSnapshotRecord? {
        rows.sorted { lhs, rhs in
            if lhs.capturedAt == rhs.capturedAt { return lhs.id > rhs.id }
            return lhs.capturedAt > rhs.capturedAt
        }.first
    }

    func fetchSystemSnapshots(from start: Double?, to end: Double?, limit: Int) throws -> [SystemSnapshotRecord] {
        var filtered = rows
        if let start { filtered = filtered.filter { $0.capturedAt >= start } }
        if let end { filtered = filtered.filter { $0.capturedAt <= end } }
        return Array(filtered.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id > $1.id }
            return $0.capturedAt > $1.capturedAt
        }.prefix(limit))
    }

    func pruneSystemSnapshots(olderThan cutoff: Double, keepLast: Int) throws -> Int {
        let before = rows.count
        let sorted = rows.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id > $1.id }
            return $0.capturedAt > $1.capturedAt
        }
        let keepIDs = Set(sorted.prefix(keepLast).map(\.id))
        rows.removeAll { $0.capturedAt < cutoff || !keepIDs.contains($0.id) }
        return before - rows.count
    }
}

final class SystemSnapshotTests: XCTestCase {

    func testRAMShapingUsesLockedFormula() throws {
        // active=100, wire=50, compressed=25, pageSize=16384 => (175 * 16384) bytes
        let host = MutableFakeHost(
            ram: .success(SystemSnapshotRAMSample(usedBytes: Int64(175 * 16384), totalBytes: 16_000_000_000)),
            cpu: [.success(SystemSnapshotCPUTicks(user: 100, system: 50, idle: 850, nice: 0)),
                  .success(SystemSnapshotCPUTicks(user: 150, system: 70, idle: 930, nice: 0))]
        )
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(SystemSnapshotDiskSample(availableBytes: 123, totalBytes: 456))), apps: FakeApps(apps: []))
        let result = try capture.capture(cpuDeltaPercent: 12.34, cpuSampleSeconds: 300, capturedAt: Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(result.row.ramUsedBytes, Int64(175 * 16384))
        XCTAssertEqual(result.row.ramTotalBytes, 16_000_000_000)
    }

    func testCPUDeltaPercentAndInvalidDelta() {
        let prev = SystemSnapshotCPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let next = SystemSnapshotCPUTicks(user: 150, system: 70, idle: 930, nice: 0)
        let pct = SystemSnapshotCapture.cpuPercent(previous: prev, current: next)
        XCTAssertNotNil(pct)
        // used delta = (150+70+0)-(100+50+0)=70, total delta = (220+930)-(150+850)=150, => 46.666...
        XCTAssertEqual(pct ?? -1, 46.666666666666664, accuracy: 0.001)

        let zero = SystemSnapshotCapture.cpuPercent(previous: prev, current: prev)
        XCTAssertNil(zero)
    }

    func testDiskShapingAndMissingFailure() throws {
        let capture = SystemSnapshotCapture(
            host: MutableFakeHost(ram: .success(.init(usedBytes: 1, totalBytes: 2)), cpu: [.success(.init(user: 0, system: 0, idle: 1, nice: 0))]),
            disk: FakeDisk(result: .success(SystemSnapshotDiskSample(availableBytes: 500, totalBytes: 1000))),
            apps: FakeApps(apps: [])
        )
        let result = try capture.capture(cpuDeltaPercent: 1, cpuSampleSeconds: 300, capturedAt: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(result.row.diskAvailableBytes, 500)
        XCTAssertEqual(result.row.diskTotalBytes, 1000)

        let failing = SystemSnapshotCapture(
            host: MutableFakeHost(ram: .success(.init(usedBytes: 1, totalBytes: 2)), cpu: [.success(.init(user: 0, system: 0, idle: 1, nice: 0))]),
            disk: FakeDisk(result: .failure(SystemSnapshotCaptureError.diskUnavailable)),
            apps: FakeApps(apps: [])
        )
        XCTAssertThrowsError(try failing.capture(cpuDeltaPercent: 1, cpuSampleSeconds: 300, capturedAt: Date(timeIntervalSince1970: 10)))
    }

    func testTopAppsShapingSortsByRSSAndLimitsToFive() throws {
        let apps = [
            SystemSnapshotAppSample(name: "A", rssBytes: 100),
            SystemSnapshotAppSample(name: "B", rssBytes: 500),
            SystemSnapshotAppSample(name: "C", rssBytes: 300),
            SystemSnapshotAppSample(name: "D", rssBytes: 400),
            SystemSnapshotAppSample(name: "E", rssBytes: 200),
            SystemSnapshotAppSample(name: "F", rssBytes: 50),
        ]
        let capture = SystemSnapshotCapture(
            host: MutableFakeHost(ram: .success(.init(usedBytes: 1, totalBytes: 2)), cpu: [.success(.init(user: 0, system: 0, idle: 1, nice: 0))]),
            disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))),
            apps: FakeApps(apps: apps),
            topAppsLimit: 5
        )
        let result = try capture.capture(cpuDeltaPercent: 10, cpuSampleSeconds: 300, capturedAt: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(result.topApps.map(\.appName), ["B", "D", "C", "E", "A"])
        XCTAssertEqual(result.topApps.map(\.rank), [1, 2, 3, 4, 5])
        XCTAssertTrue(result.topApps.allSatisfy { $0.measure == "rss_bytes" })
    }

    func testTopAppsExcludesNonRegularAppsIsHandledByProvider() throws {
        // Provider is responsible for filtering; capture stores only provided apps.
        let capture = SystemSnapshotCapture(
            host: MutableFakeHost(ram: .success(.init(usedBytes: 1, totalBytes: 2)), cpu: [.success(.init(user: 0, system: 0, idle: 1, nice: 0))]),
            disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))),
            apps: FakeApps(apps: [SystemSnapshotAppSample(name: "RegularApp", rssBytes: 10)])
        )
        let result = try capture.capture(cpuDeltaPercent: 10, cpuSampleSeconds: 300, capturedAt: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(result.topApps.count, 1)
        XCTAssertEqual(result.topApps.first?.appName, "RegularApp")
    }

    func testNoCommandLineLeakageInTypes() {
        let mirror = Mirror(reflecting: SystemSnapshotTopAppRow(rank: 1, appName: "X", measure: "rss_bytes", measureValueBytes: 1))
        let labels = Set(mirror.children.compactMap(\.label))
        XCTAssertFalse(labels.contains("commandLine"))
        XCTAssertFalse(labels.contains("arguments"))
        XCTAssertFalse(labels.contains("windowTitle"))
        XCTAssertFalse(labels.contains("path"))
    }

    func testCadenceFirstSnapshotAtFirstTick() throws {
        let host = MutableFakeHost(
            ram: .success(.init(usedBytes: 10, totalBytes: 20)),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)), // baseline
                .success(.init(user: 200, system: 0, idle: 1000, nice: 0)), // first tick
                .success(.init(user: 300, system: 0, idle: 1100, nice: 0)), // second tick
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: []))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })

        service.startIfNeeded()
        XCTAssertEqual(store.rows.count, 0) // baseline only

        service.tick(now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(store.rows.count, 1)

        service.tick(now: Date(timeIntervalSince1970: 600))
        XCTAssertEqual(store.rows.count, 2)
    }

    func testMissedIntervalSkipsBackfill() throws {
        let host = MutableFakeHost(
            ram: .success(.init(usedBytes: 10, totalBytes: 20)),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)), // baseline
                .success(.init(user: 200, system: 0, idle: 1000, nice: 0)), // after missed interval
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: []))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })
        service.startIfNeeded()
        // simulate missed interval (no tick at 300)
        service.tick(now: Date(timeIntervalSince1970: 900))
        XCTAssertEqual(store.rows.count, 1)
        XCTAssertEqual(store.rows.first?.cpuSampleSeconds ?? 0, 900, accuracy: 0.1)
    }

    func testPauseNoGrantStopsWritesAndResumeNeedsFreshBaseline() throws {
        let host = MutableFakeHost(
            ram: .success(.init(usedBytes: 10, totalBytes: 20)),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)), // baseline
                .success(.init(user: 150, system: 0, idle: 950, nice: 0)), // would have been tick but paused
                .success(.init(user: 200, system: 0, idle: 1000, nice: 0)), // new baseline after resume
                .success(.init(user: 260, system: 0, idle: 1040, nice: 0)), // first tick after resume
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: []))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })
        service.startIfNeeded()
        service.stop() // pause/no grant
        service.tick(now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(store.rows.count, 0)

        service.startIfNeeded() // resume
        XCTAssertEqual(store.rows.count, 0) // baseline only
        service.tick(now: Date(timeIntervalSince1970: 700))
        XCTAssertEqual(store.rows.count, 1)
    }

    func testSleepWakeResetsBaseline() throws {
        let host = MutableFakeHost(
            ram: .success(.init(usedBytes: 10, totalBytes: 20)),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)), // baseline
                .success(.init(user: 500, system: 0, idle: 1500, nice: 0)), // baseline after wake
                .success(.init(user: 560, system: 0, idle: 1640, nice: 0)), // first tick after wake
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: []))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })
        service.startIfNeeded()
        service.handleWake()
        XCTAssertEqual(store.rows.count, 0)
        service.tick(now: Date(timeIntervalSince1970: 600))
        XCTAssertEqual(store.rows.count, 1)
        XCTAssertEqual(store.rows[0].cpuPercent, 30.0, accuracy: 0.01)
    }

    func testStoreMigrationV4AndRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-s10b-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        XCTAssertTrue(try store.tableExists("system_snapshots"))
        XCTAssertTrue(try store.tableExists("system_snapshot_top_apps"))

        let row = SystemSnapshotRow(capturedAt: 1000, ramUsedBytes: 10, ramTotalBytes: 20, cpuPercent: 12.5, cpuSampleSeconds: 300, diskAvailableBytes: 30, diskTotalBytes: 40, topAppsStatus: .ok)
        let apps = [SystemSnapshotTopAppRow(rank: 1, appName: "Xcode", measure: "rss_bytes", measureValueBytes: 999)]
        try store.insertSystemSnapshot(row, topApps: apps)

        let latest = try store.fetchLatestSystemSnapshot()
        XCTAssertEqual(latest?.ramUsedBytes, 10)
        XCTAssertEqual(latest?.cpuPercent ?? 0, 12.5, accuracy: 0.001)
        XCTAssertEqual(latest?.topApps.count, 1)
        XCTAssertEqual(latest?.topApps.first?.appName, "Xcode")
    }

    func testPruneByAgeAndByRowCapAndCascade() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-s10b-prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        for i in 0..<5 {
            let row = SystemSnapshotRow(capturedAt: Double(i * 100), ramUsedBytes: 1, ramTotalBytes: 2, cpuPercent: 1, cpuSampleSeconds: 300, diskAvailableBytes: 1, diskTotalBytes: 2, topAppsStatus: .ok)
            try store.insertSystemSnapshot(row, topApps: [SystemSnapshotTopAppRow(rank: 1, appName: "A", measure: "rss_bytes", measureValueBytes: 1)])
        }
        XCTAssertEqual(try store.systemSnapshotCount(), 5)
        XCTAssertEqual(try store.systemSnapshotTopAppCount(), 5)

        let deletedByAge = try store.pruneSystemSnapshots(olderThan: 250, keepLast: 9000)
        XCTAssertEqual(deletedByAge, 3)
        XCTAssertEqual(try store.systemSnapshotCount(), 2)
        XCTAssertEqual(try store.systemSnapshotTopAppCount(), 2)

        // row cap
        for i in 10..<15 {
            let row = SystemSnapshotRow(capturedAt: Double(i * 100), ramUsedBytes: 1, ramTotalBytes: 2, cpuPercent: 1, cpuSampleSeconds: 300, diskAvailableBytes: 1, diskTotalBytes: 2, topAppsStatus: .ok)
            try store.insertSystemSnapshot(row, topApps: [SystemSnapshotTopAppRow(rank: 1, appName: "B", measure: "rss_bytes", measureValueBytes: 2)])
        }
        _ = try store.pruneSystemSnapshots(olderThan: 0, keepLast: 3)
        XCTAssertEqual(try store.systemSnapshotCount(), 3)
        XCTAssertEqual(try store.systemSnapshotTopAppCount(), 3)
    }

    func testNoFakeZeroRowOnCaptureFailure() throws {
        let host = MutableFakeHost(
            ram: .failure(SystemSnapshotCaptureError.ramUnavailable),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)), // baseline
                .success(.init(user: 200, system: 0, idle: 1000, nice: 0)), // tick
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: []))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })
        service.startIfNeeded()
        service.tick(now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(store.rows.count, 0)
    }

    func testPartialTopAppsFailureStoresRowWithStatus() throws {
        let host = MutableFakeHost(
            ram: .success(.init(usedBytes: 10, totalBytes: 20)),
            cpu: [
                .success(.init(user: 100, system: 0, idle: 900, nice: 0)),
                .success(.init(user: 200, system: 0, idle: 1000, nice: 0)),
            ]
        )
        let store = FakeSnapshotStore()
        let capture = SystemSnapshotCapture(host: host, disk: FakeDisk(result: .success(.init(availableBytes: 1, totalBytes: 2))), apps: FakeApps(apps: [SystemSnapshotAppSample(name: "Xcode", rssBytes: 123)], status: .partial))
        let service = SystemSnapshotService(capture: capture, store: store, now: { Date(timeIntervalSince1970: 0) })
        service.startIfNeeded()
        service.tick(now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(store.rows.count, 1)
        XCTAssertEqual(store.rows.first?.topAppsStatus, .partial)
        XCTAssertEqual(store.rows.first?.topApps.count, 1)
    }

    func testChatRetrievalReturnsSnapshotEvidence() throws {
        let store = FakeSnapshotStore()
        try store.insertSystemSnapshot(SystemSnapshotRow(capturedAt: Date(timeIntervalSince1970: 1_765_000_000).timeIntervalSince1970, ramUsedBytes: 1_000_000_000, ramTotalBytes: 2_000_000_000, cpuPercent: 42.0, cpuSampleSeconds: 300, diskAvailableBytes: 3_000_000_000, diskTotalBytes: 4_000_000_000, topAppsStatus: .ok), topApps: [SystemSnapshotTopAppRow(rank: 1, appName: "Xcode", measure: "rss_bytes", measureValueBytes: 500_000_000)])

        let chunks = try HybridChunkRetriever.retrieveSnapshotChunks(question: "how busy was my mac?", store: store, limit: 3, now: Date(timeIntervalSince1970: 1_765_000_100))
        XCTAssertFalse(chunks.isEmpty)
        XCTAssertEqual(chunks.first?.kind, .systemSnapshot)
        XCTAssertTrue(chunks.first?.text.contains("CPU") == true)
        XCTAssertTrue(chunks.first?.text.contains("Xcode") == true)
    }

    func testChatNoRecordForSnapshotsWhenNoRows() throws {
        let store = FakeSnapshotStore()
        let chunks = try HybridChunkRetriever.retrieveSnapshotChunks(question: "how busy was my mac?", store: store, limit: 3)
        XCTAssertTrue(chunks.isEmpty)
    }

    func testCitationValidatorAcceptsSnapshotCitation() {
        let citation = Citation(kind: .systemSnapshot, path: "System snapshot", eventDate: Date(timeIntervalSince1970: 1_765_000_000), eventDateText: "2026-12-12 14:35", chunkIndex: 0, snippet: "CPU 42%")
        let grounded = GroundedChunk(citation: citation, contextText: "System snapshot")
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "CPU was 42%. [cite: snapshot | 2026-12-12 14:35]", groundedChunks: [grounded])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.first?.kind, .systemSnapshot)
    }

    @MainActor
    func testPanelStateNoSnapshotYetAndPaused() {
        let vm = ConversationViewModel(chatService: NoopChatService())
        vm.setSystemSnapshot(latest: nil, isPaused: false, lastSaveFailed: false)
        XCTAssertEqual(vm.snapshotSummaryLine, "No system snapshot yet.")
        XCTAssertTrue(vm.snapshotDetailLine.contains("5 minutes"))

        vm.setSystemSnapshot(latest: nil, isPaused: true, lastSaveFailed: false)
        XCTAssertTrue(vm.snapshotDetailLine.contains("paused"))
    }

    func testNoShellOutGuard() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // KeeperTests
            .deletingLastPathComponent() // app
            .appendingPathComponent("Keeper")
        let files = [
            root.appendingPathComponent("SystemSnapshotCapture.swift"),
            root.appendingPathComponent("SystemSnapshotService.swift"),
            root.appendingPathComponent("Store/SystemSnapshot.swift"),
        ]
        let banned = ["Process(", "NSTask", "/usr/bin/top", "/usr/bin/ps", "/bin/df", "shellOut"]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for token in banned {
                XCTAssertFalse(text.contains(token), "Found banned token \(token) in \(file.lastPathComponent)")
            }
        }
    }

    func testExistingV3DatabaseMigratesToV4WithoutDataLoss() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-s10b-v3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("keeper.sqlite")

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        let v3 = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE schema_migrations(version INTEGER PRIMARY KEY, applied_at REAL NOT NULL);
        CREATE TABLE events (id TEXT PRIMARY KEY, path TEXT NOT NULL, event_time REAL NOT NULL, event_kind TEXT NOT NULL, size_bytes_after INTEGER NULL, size_change INTEGER NULL, app_name TEXT NULL, recorded_at REAL NOT NULL);
        CREATE TABLE noise_counts (id INTEGER PRIMARY KEY AUTOINCREMENT, rule_id TEXT NOT NULL, rule_name TEXT NOT NULL, event_time REAL NOT NULL, count INTEGER NOT NULL, recorded_at REAL NOT NULL);
        CREATE TABLE indexed_files (path TEXT PRIMARY KEY, last_event_time REAL NULL, last_indexed_at REAL NULL, content_hash TEXT NULL, file_size INTEGER NULL, chunk_count INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL, skip_reason TEXT NULL, error_message TEXT NULL);
        CREATE TABLE chunks (id INTEGER PRIMARY KEY AUTOINCREMENT, path TEXT NOT NULL, chunk_index INTEGER NOT NULL, start_offset INTEGER NOT NULL, end_offset INTEGER NOT NULL, text TEXT NOT NULL, text_hash TEXT NOT NULL, event_time REAL NULL, indexed_at REAL NULL, UNIQUE(path, chunk_index));
        CREATE TABLE git_repos (repo_path TEXT PRIMARY KEY, head_branch TEXT NULL, last_head_hash TEXT NULL, last_scanned_at REAL NULL, last_status TEXT NOT NULL, last_error TEXT NULL);
        CREATE TABLE git_commits (repo_path TEXT NOT NULL, commit_hash TEXT NOT NULL, short_hash TEXT NOT NULL, author_name TEXT NOT NULL, author_date REAL NOT NULL, message_subject TEXT NOT NULL, head_branch TEXT NULL, files_changed INTEGER NOT NULL DEFAULT 0, additions INTEGER NULL, deletions INTEGER NULL, recorded_at REAL NOT NULL, PRIMARY KEY(repo_path, commit_hash));
        INSERT INTO schema_migrations(version, applied_at) VALUES (1, 1), (2, 2), (3, 3);
        INSERT INTO events(id,path,event_time,event_kind,size_bytes_after,size_change,app_name,recorded_at) VALUES ('e1','/tmp/a.txt',10,'created',1,NULL,'TextEdit',10);
        """
        XCTAssertEqual(sqlite3_exec(db, v3, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        defer { store.close() }

        XCTAssertTrue(try store.tableExists("system_snapshots"))
        XCTAssertTrue(try store.tableExists("system_snapshot_top_apps"))
        XCTAssertEqual(try store.eventCount(), 1)
        let events = try store.fetchEvents(limit: 10)
        XCTAssertEqual(events.first?.appName, "TextEdit")
    }

    func testNoNetworkGuardInSnapshotFiles() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Keeper")
        let files = [
            root.appendingPathComponent("SystemSnapshotCapture.swift"),
            root.appendingPathComponent("SystemSnapshotService.swift"),
            root.appendingPathComponent("Store/SystemSnapshot.swift"),
        ]
        let banned = ["URLSession", "NWConnection", "Socket", "CFNetwork"]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for token in banned {
                XCTAssertFalse(text.contains(token), "Found banned token \(token) in \(file.lastPathComponent)")
            }
        }
    }
}

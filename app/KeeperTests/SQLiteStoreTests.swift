import XCTest
@testable import Keeper

final class SQLiteStoreTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testOpensInWALMode() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.journalMode().lowercased(), "wal")
        store.close()
    }

    func testMigratesSchema() throws {
        let store = try makeStore()
        XCTAssertTrue(try store.tableExists("schema_migrations"))
        XCTAssertTrue(try store.tableExists("events"))
        XCTAssertTrue(try store.tableExists("noise_counts"))
        store.close()
    }

    func testRoundTripChangeRecord() throws {
        let store = try makeStore()
        let record = ChangeRecord(
            id: UUID(),
            path: "/Users/test/Documents/file.txt",
            eventTime: Date(timeIntervalSince1970: 1_700_000_100),
            eventKind: .modified,
            sizeBytesAfter: 42,
            sizeChange: 10,
            appName: nil
        )

        try store.insertBatch(events: [StoreRow.eventRow(from: record)], noiseCounts: [])
        let rows = try store.fetchEvents()

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(StoreRow.changeRecord(from: rows[0]), record)
        store.close()
    }

    func testRoundTripNoiseCount() throws {
        let store = try makeStore()
        let noise = NoiseCount(
            ruleID: "browser-cache",
            ruleName: "Browser cache",
            eventTime: Date(timeIntervalSince1970: 1_700_000_200),
            count: 3
        )

        try store.insertBatch(events: [], noiseCounts: [StoreRow.noiseRow(from: noise)])
        let rows = try store.fetchNoiseCounts()

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(StoreRow.noiseCount(from: rows[0]), noise)
        store.close()
    }

    func testBatchFlushWritesInTransaction() throws {
        let store = try makeStore()
        let r1 = ChangeRecord(path: "/tmp/a.txt", eventTime: Date(timeIntervalSince1970: 1), eventKind: .created, sizeBytesAfter: 1, sizeChange: nil, appName: nil)
        let r2 = ChangeRecord(path: "/tmp/b.txt", eventTime: Date(timeIntervalSince1970: 2), eventKind: .modified, sizeBytesAfter: 2, sizeChange: 1, appName: nil)
        let n1 = NoiseCount(ruleID: "logs", ruleName: "Logs", eventTime: Date(timeIntervalSince1970: 3), count: 1)
        let n2 = NoiseCount(ruleID: "cache", ruleName: "Cache", eventTime: Date(timeIntervalSince1970: 4), count: 2)

        try store.insertBatch(events: [StoreRow.eventRow(from: r1), StoreRow.eventRow(from: r2)], noiseCounts: [StoreRow.noiseRow(from: n1), StoreRow.noiseRow(from: n2)])

        XCTAssertEqual(try store.eventCount(), 2)
        XCTAssertEqual(try store.noiseCount(), 2)
        store.close()
    }

    func testUnflushedBatchIsNotDurableButCommittedBatchSurvivesReopen() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()

        let committed = ChangeRecord(path: "/tmp/committed.txt", eventTime: Date(timeIntervalSince1970: 10), eventKind: .created, sizeBytesAfter: 1, sizeChange: nil, appName: nil)
        try store.insertBatch(events: [StoreRow.eventRow(from: committed)], noiseCounts: [])
        XCTAssertEqual(try store.eventCount(), 1)

        // Simulate crash: close without any further flush work (no pending queue at store layer).
        store.closeWithoutFlushForTesting()

        let reopened = SQLiteStore(paths: paths)
        try reopened.open()
        let rows = try reopened.fetchEvents()
        XCTAssertEqual(try reopened.eventCount(), 1)
        XCTAssertEqual(rows.first.map { $0.path }, "/tmp/committed.txt")
        reopened.close()
    }

    func testRoundTripPreservesNilSizeChangeAndAppName() throws {
        let store = try makeStore()
        let record = ChangeRecord(
            path: "/tmp/new.txt",
            eventTime: Date(timeIntervalSince1970: 100),
            eventKind: .deleted,
            sizeBytesAfter: nil,
            sizeChange: nil,
            appName: nil
        )
        try store.insertBatch(events: [StoreRow.eventRow(from: record)], noiseCounts: [])
        let fetched = try store.fetchEvents().compactMap(StoreRow.changeRecord(from:)).first
        XCTAssertEqual(fetched?.sizeBytesAfter, nil)
        XCTAssertEqual(fetched?.sizeChange, nil)
        XCTAssertEqual(fetched?.appName, nil)
        XCTAssertEqual(fetched?.eventKind, .deleted)
        store.close()
    }

    // MARK: - Helpers

    private func makeStore() throws -> SQLiteStore {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()
        return store
    }

    private func makePaths() -> StorePaths {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keeper-store-tests-\(UUID().uuidString)", isDirectory: true)
        tempDirs.append(dir)
        return StorePaths(directoryURL: dir)
    }
}

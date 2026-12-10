import XCTest
@testable import Keeper

final class StoreBackupTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testBackupCopyCreatedBySQLiteBackupAPI() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()

        let record = ChangeRecord(path: "/tmp/backup.txt", eventTime: Date(timeIntervalSince1970: 42), eventKind: .created, sizeBytesAfter: 10, sizeChange: nil, appName: nil)
        try store.insertBatch(events: [StoreRow.eventRow(from: record)], noiseCounts: [])

        try store.backup()

        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.backupURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.databaseURL.path))

        // Backup is a valid SQLite DB with the committed data.
        let backupStore = SQLiteStore(paths: StorePaths(directoryURL: paths.directoryURL, databaseName: "keeper.backup.sqlite", backupName: "unused.sqlite"))
        try backupStore.open()
        XCTAssertEqual(try backupStore.journalMode().lowercased(), "wal")
        XCTAssertEqual(try backupStore.eventCount(), 1)
        XCTAssertEqual(try backupStore.fetchEvents().first?.path, "/tmp/backup.txt")
        backupStore.close()

        // Main DB remains readable.
        XCTAssertEqual(try store.eventCount(), 1)
        store.close()
    }

    func testCloseCreatesBackupAndFlushes() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()
        let sink = SQLiteStoreSink(store: store, batchLimit: 100, flushInterval: 60, checkpointInterval: 0, backupInterval: 0)

        sink.receive(record: ChangeRecord(path: "/tmp/close-backup.txt", eventTime: Date(timeIntervalSince1970: 99), eventKind: .modified, sizeBytesAfter: 1, sizeChange: nil, appName: nil))
        XCTAssertEqual(sink.status().pendingEventCount, 1)

        try sink.close()

        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.backupURL.path))

        let backupStore = SQLiteStore(paths: StorePaths(directoryURL: paths.directoryURL, databaseName: "keeper.backup.sqlite", backupName: "unused2.sqlite"))
        try backupStore.open()
        XCTAssertEqual(try backupStore.eventCount(), 1)
        backupStore.close()
    }

    // MARK: - Helpers

    private func makePaths() -> StorePaths {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keeper-backup-tests-\(UUID().uuidString)", isDirectory: true)
        tempDirs.append(dir)
        return StorePaths(directoryURL: dir)
    }

    private func waitFor(_ condition: @escaping () -> Bool, timeout: TimeInterval = 2.0) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        XCTFail("Condition not met within \(timeout)s")
    }
}

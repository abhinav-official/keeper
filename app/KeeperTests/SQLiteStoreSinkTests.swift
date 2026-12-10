import XCTest
@testable import Keeper

final class SQLiteStoreSinkTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs {
            try? FileManager.default.removeItem(at: dir)
        }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testFlushOnThreshold() throws {
        let store = try makeStore()
        let sink = SQLiteStoreSink(store: store, batchLimit: 2, flushInterval: 60, checkpointInterval: 0, backupInterval: 0)

        sink.receive(record: sampleRecord(path: "/tmp/a.txt"))
        sink.receive(record: sampleRecord(path: "/tmp/b.txt"))

        waitFor {
            (try? store.eventCount()) == 2
        }

        XCTAssertEqual(try store.eventCount(), 2)
        XCTAssertEqual(sink.status().pendingEventCount, 0)
        try sink.close()
    }

    func testFlushOnTimer() throws {
        let store = try makeStore()
        let sink = SQLiteStoreSink(store: store, batchLimit: 100, flushInterval: 0.05, checkpointInterval: 0, backupInterval: 0)
        sink.startTimers()

        sink.receive(record: sampleRecord(path: "/tmp/timer.txt"))

        waitFor {
            (try? store.eventCount()) == 1
        }

        XCTAssertEqual(try store.eventCount(), 1)
        try sink.close()
    }

    func testCloseFlushesPending() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()
        let sink = SQLiteStoreSink(store: store, batchLimit: 100, flushInterval: 60, checkpointInterval: 0, backupInterval: 0)

        sink.receive(record: sampleRecord(path: "/tmp/close.txt"))
        sink.receiveNoise(NoiseCount(ruleID: "logs", ruleName: "Logs", eventTime: Date(timeIntervalSince1970: 5), count: 1))

        // status() syncs on sink queue, so both async receives have been processed.
        let pending = sink.status()
        XCTAssertEqual(pending.pendingEventCount, 1)
        XCTAssertEqual(pending.pendingNoiseCount, 1)
        XCTAssertEqual(try store.eventCount(), 0)
        XCTAssertEqual(try store.noiseCount(), 0)

        try sink.close()

        XCTAssertNil(sink.status().lastError, "Unexpected store error: \(sink.status().lastError ?? "")")

        let reopened = SQLiteStore(paths: paths)
        try reopened.open()
        XCTAssertEqual(try reopened.eventCount(), 1)
        XCTAssertEqual(try reopened.noiseCount(), 1)
        reopened.close()
    }

    func testUnflushedBatchIsNotDurable() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()
        let sink = SQLiteStoreSink(store: store, batchLimit: 100, flushInterval: 60, checkpointInterval: 0, backupInterval: 0)

        // Commit one record.
        sink.receive(record: sampleRecord(path: "/tmp/committed.txt"))
        try sink.flush()
        XCTAssertEqual(try store.eventCount(), 1)

        // Enqueue another record but do NOT flush/close.
        sink.receive(record: sampleRecord(path: "/tmp/lost.txt"))
        // status() syncs on sink queue, so the async receive has been processed.
        XCTAssertEqual(sink.status().pendingEventCount, 1)

        // Simulate crash: close DB handle without sink flush/close.
        store.closeWithoutFlushForTesting()

        let reopened = SQLiteStore(paths: paths)
        try reopened.open()
        let rows = try reopened.fetchEvents()
        XCTAssertEqual(try reopened.eventCount(), 1)
        XCTAssertEqual(rows.map(\.path), ["/tmp/committed.txt"])
        reopened.close()
    }

    func testReceivePreservesFields() throws {
        let store = try makeStore()
        let sink = SQLiteStoreSink(store: store, batchLimit: 10, flushInterval: 60, checkpointInterval: 0, backupInterval: 0)
        let record = ChangeRecord(
            id: UUID(),
            path: "/Users/test/file.swift",
            eventTime: Date(timeIntervalSince1970: 1_700_000_000),
            eventKind: .renamed,
            sizeBytesAfter: nil,
            sizeChange: nil,
            appName: nil
        )
        let noise = NoiseCount(ruleID: "derived", ruleName: "DerivedData", eventTime: Date(timeIntervalSince1970: 1_700_000_001), count: 7)

        sink.receive(record: record)
        sink.receiveNoise(noise)
        try sink.flush()

        let events = try store.fetchEvents().compactMap(StoreRow.changeRecord(from:))
        let noises = try store.fetchNoiseCounts().map(StoreRow.noiseCount(from:))
        XCTAssertEqual(events, [record])
        XCTAssertEqual(noises, [noise])
        try sink.close()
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
            .appendingPathComponent("keeper-sink-tests-\(UUID().uuidString)", isDirectory: true)
        tempDirs.append(dir)
        return StorePaths(directoryURL: dir)
    }

    private func sampleRecord(path: String) -> ChangeRecord {
        ChangeRecord(
            path: path,
            eventTime: Date(timeIntervalSince1970: 1_700_000_500),
            eventKind: .modified,
            sizeBytesAfter: 100,
            sizeChange: 1,
            appName: nil
        )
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

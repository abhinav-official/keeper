import XCTest
@testable import Keeper

final class IndexQueueTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testQueueIndexesEnqueuedPathInBackground() throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("note.md")
        try "hello from queue".write(to: file, atomically: true, encoding: .utf8)
        let (store, queue, indexStore) = try makeQueue(root: dir.path)
        queue.start()
        queue.enqueue(path: file.path, eventTime: Date(), reason: "test")
        queue.drainNowForTesting()
        XCTAssertEqual(try indexStore.indexedFileCount(), 1)
        let chunks = try indexStore.fetchChunks(forPath: PermissionPreferences.normalize(path: file.path))
        XCTAssertEqual(chunks.count, 1)
        store.close()
    }

    func testBackfillUsesDistinctEventPathsOnly() throws {
        let dir = try makeTempDir()
        let allowed = dir.appendingPathComponent("ok.md")
        let blocked = dir.appendingPathComponent("Blocked")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let blockedFile = blocked.appendingPathComponent("nope.md")
        try "ok".write(to: allowed, atomically: true, encoding: .utf8)
        try "nope".write(to: blockedFile, atomically: true, encoding: .utf8)

        let (store, queue, indexStore) = try makeQueue(root: dir.path, excluded: [blocked.path])

        // Seed event rows as backfill source
        let e1 = StoreRow.eventRow(from: ChangeRecord(path: allowed.path, eventTime: Date(), eventKind: .modified, sizeBytesAfter: 2, sizeChange: 1, appName: nil))
        let e2 = StoreRow.eventRow(from: ChangeRecord(path: blockedFile.path, eventTime: Date(), eventKind: .modified, sizeBytesAfter: 4, sizeChange: 1, appName: nil))
        try store.insertBatch(events: [e1, e2], noiseCounts: [])

        queue.start()
        queue.backfillFromEvents()
        queue.drainNowForTesting()

        XCTAssertEqual(try indexStore.indexedFileCount(), 1)
        XCTAssertNil(try indexStore.indexedFile(path: PermissionPreferences.normalize(path: blockedFile.path))?.contentHash)
        store.close()
    }

    private func makeQueue(root: String, paused: [String] = [], excluded: [String] = []) throws -> (SQLiteStore, IndexQueue, IndexStore) {
        let dbDir = try makeTempDir()
        let store = SQLiteStore(paths: StorePaths(directoryURL: dbDir))
        try store.open()
        let indexStore = IndexStore(store: store)
        let embedder = DeterministicEmbedder()
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: [root], pausedFolderPaths: paused, excludedPaths: excluded)
        let indexer = Indexer(indexStore: indexStore, embedder: embedder, noiseMatcher: NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: [])), storePaths: StorePaths(directoryURL: dbDir), watchPolicyProvider: { policy })
        let queue = IndexQueue(indexer: indexer, store: store, policyProvider: { policy })
        return (store, queue, indexStore)
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-indexqueue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }
}

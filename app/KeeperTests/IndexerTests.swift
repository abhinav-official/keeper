import XCTest
@testable import Keeper

final class IndexerTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testIndexesAllowedFileAndRechunksOnChange() throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("note.md")
        try "first version of keeper note".write(to: file, atomically: true, encoding: .utf8)

        let (store, indexer, indexStore) = try makeIndexer(root: dir.path)
        let status1 = indexer.index(path: file.path, eventTime: Date())
        XCTAssertEqual(status1, .indexed)
        XCTAssertEqual(try indexStore.indexedChunkCount(), 1)

        // unchanged hash skips re-embed but stays indexed
        let status2 = indexer.index(path: file.path, eventTime: Date())
        XCTAssertEqual(status2, .indexed)
        XCTAssertEqual(try indexStore.indexedChunkCount(), 1)

        // changed content replaces chunks
        try "second version changed content with different words".write(to: file, atomically: true, encoding: .utf8)
        let status3 = indexer.index(path: file.path, eventTime: Date())
        XCTAssertEqual(status3, .indexed)
        let chunks = try indexStore.fetchChunks(forPath: PermissionPreferences.normalize(path: file.path))
        XCTAssertEqual(chunks.count, 1)
        XCTAssertTrue(chunks[0].text.contains("second version"))
        store.close()
    }

    func testDeletesMissingFileIndex() throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("gone.md")
        try "goodbye".write(to: file, atomically: true, encoding: .utf8)
        let (store, indexer, indexStore) = try makeIndexer(root: dir.path)
        XCTAssertEqual(indexer.index(path: file.path, eventTime: Date()), .indexed)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(indexer.index(path: file.path, eventTime: Date()), .missing)
        XCTAssertEqual(try indexStore.indexedChunkCount(), 0)
        store.close()
    }

    func testPausedPathIsSkipped() throws {
        let dir = try makeTempDir()
        let paused = dir.appendingPathComponent("Paused")
        try FileManager.default.createDirectory(at: paused, withIntermediateDirectories: true)
        let file = paused.appendingPathComponent("note.md")
        try "secret".write(to: file, atomically: true, encoding: .utf8)
        let (store, indexer, _) = try makeIndexer(root: dir.path, paused: [paused.path])
        let status = indexer.index(path: file.path, eventTime: Date())
        XCTAssertEqual(status, .skipped)
        store.close()
    }

    private func makeIndexer(root: String, paused: [String] = [], excluded: [String] = []) throws -> (SQLiteStore, Indexer, IndexStore) {
        let dbDir = try makeTempDir()
        let store = SQLiteStore(paths: StorePaths(directoryURL: dbDir))
        try store.open()
        let indexStore = IndexStore(store: store)
        let embedder = DeterministicEmbedder()
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: [root], pausedFolderPaths: paused, excludedPaths: excluded)
        let indexer = Indexer(indexStore: indexStore, embedder: embedder, noiseMatcher: NoiseRuleMatcher(rules: NoiseRules(version: 1, rules: [])), storePaths: StorePaths(directoryURL: dbDir), watchPolicyProvider: { policy })
        return (store, indexer, indexStore)
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-indexer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }
}

import XCTest
@testable import Keeper

final class HybridChunkRetrieverTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testRetrieveReturnsPolicyFilteredChunks() throws {
        let store = try makeStore()
        let index = IndexStore(store: store)
        let embedder = DeterministicEmbedder()
        let t = Date().timeIntervalSince1970

        let chunksA = [IndexedChunk(path: "/allowed/a.md", chunkIndex: 0, startOffset: 0, endOffset: 5, text: "alpha keeper notes", textHash: "a", eventTime: t, indexedAt: t)]
        let embA = try embedder.embed(texts: ["alpha keeper notes"])
        try index.replaceChunks(forPath: "/allowed/a.md", chunks: chunksA, embeddings: embA, eventTime: t, contentHash: "ha", fileSize: 10)

        let chunksB = [IndexedChunk(path: "/blocked/b.md", chunkIndex: 0, startOffset: 0, endOffset: 5, text: "alpha secret notes", textHash: "b", eventTime: t, indexedAt: t)]
        let embB = try embedder.embed(texts: ["alpha secret notes"])
        try index.replaceChunks(forPath: "/blocked/b.md", chunks: chunksB, embeddings: embB, eventTime: t, contentHash: "hb", fileSize: 10)

        let retriever = HybridChunkRetriever(indexStore: index, embedder: embedder, limit: 6)
        let policy = WatchPolicy(scopeMode: .pickedFolders, allowedRoots: ["/allowed"], pausedFolderPaths: [], excludedPaths: [])
        let results = try retriever.retrieve(question: "alpha notes", policy: policy)

        XCTAssertFalse(results.isEmpty)
        XCTAssertTrue(results.allSatisfy { $0.path.hasPrefix("/allowed") })
        XCTAssertFalse(results.contains(where: { $0.path.contains("/blocked") }))
        store.close()
    }


    // MARK: - helpers

    private func makeStore() throws -> SQLiteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        let store = try SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        return store
    }

}

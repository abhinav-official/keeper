import XCTest
@testable import Keeper

final class IndexStoreTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testSchemaV2TablesExist() throws {
        let store = try makeStore()
        XCTAssertTrue(try store.tableExists("indexed_files"))
        XCTAssertTrue(try store.tableExists("chunks"))
        XCTAssertTrue(try store.tableExists("chunks_fts"))
        XCTAssertTrue(try store.tableExists("chunks_vec"))
        store.close()
    }

    func testReplaceChunksIsAtomicPerPath() throws {
        let store = try makeStore()
        let index = IndexStore(store: store)
        let t = Date().timeIntervalSince1970
        let c1 = IndexedChunk(path: "/tmp/a.md", chunkIndex: 0, startOffset: 0, endOffset: 5, text: "hello world", textHash: "h1", eventTime: t, indexedAt: t)
        let c2 = IndexedChunk(path: "/tmp/a.md", chunkIndex: 1, startOffset: 6, endOffset: 11, text: "keeper index", textHash: "h2", eventTime: t, indexedAt: t)
        let embedder = DeterministicEmbedder()
        let emb = [try embedder.embed(texts: ["hello world"])[0], try embedder.embed(texts: ["keeper index"])[0]]
        try index.replaceChunks(forPath: "/tmp/a.md", chunks: [c1, c2], embeddings: emb, eventTime: t, contentHash: "hash1", fileSize: 11)

        XCTAssertEqual(try index.indexedChunkCount(), 2)
        XCTAssertEqual(try index.indexedFileCount(), 1)

        // Replace with one chunk
        let c3 = IndexedChunk(path: "/tmp/a.md", chunkIndex: 0, startOffset: 0, endOffset: 3, text: "new", textHash: "h3", eventTime: t + 1, indexedAt: t + 1)
        let emb2 = [try embedder.embed(texts: ["new"])[0]]
        try index.replaceChunks(forPath: "/tmp/a.md", chunks: [c3], embeddings: emb2, eventTime: t + 1, contentHash: "hash2", fileSize: 3)

        XCTAssertEqual(try index.indexedChunkCount(), 1)
        let chunks = try index.fetchChunks(forPath: "/tmp/a.md")
        XCTAssertEqual(chunks.map(\.text), ["new"])
        store.close()
    }

    func testDeleteMissingRemovesChunks() throws {
        let store = try makeStore()
        let index = IndexStore(store: store)
        let t = Date().timeIntervalSince1970
        let c1 = IndexedChunk(path: "/tmp/gone.md", chunkIndex: 0, startOffset: 0, endOffset: 4, text: "gone", textHash: "h", eventTime: t, indexedAt: t)
        let emb = [try DeterministicEmbedder().embed(texts: ["gone"])[0]]
        try index.replaceChunks(forPath: "/tmp/gone.md", chunks: [c1], embeddings: emb, eventTime: t, contentHash: "h", fileSize: 4)
        XCTAssertEqual(try index.indexedChunkCount(), 1)

        try index.markMissing(path: "/tmp/gone.md", eventTime: t + 1)
        XCTAssertEqual(try index.indexedChunkCount(), 0)
        let row = try index.indexedFile(path: "/tmp/gone.md")
        XCTAssertEqual(row?.status, .missing)
        store.close()
    }

    func testHybridSearchReturnsFTSMatch() throws {
        let store = try makeStore()
        let index = IndexStore(store: store)
        let t = Date().timeIntervalSince1970
        let embeder = DeterministicEmbedder()
        let c1 = IndexedChunk(path: "/tmp/alpha.md", chunkIndex: 0, startOffset: 0, endOffset: 20, text: "keeper remembers files on your mac", textHash: "a", eventTime: t, indexedAt: t)
        let c2 = IndexedChunk(path: "/tmp/beta.md", chunkIndex: 0, startOffset: 0, endOffset: 20, text: "banana smoothie recipe with oats", textHash: "b", eventTime: t, indexedAt: t)
        let embs = try embeder.embed(texts: [c1.text, c2.text])
        try index.replaceChunks(forPath: c1.path, chunks: [c1], embeddings: [embs[0]], eventTime: t, contentHash: "a", fileSize: 20)
        try index.replaceChunks(forPath: c2.path, chunks: [c2], embeddings: [embs[1]], eventTime: t, contentHash: "b", fileSize: 20)

        let queryEmb = try embeder.embed(texts: ["what did keeper remember on my mac"])[0]
        let hits = try index.search(query: "keeper mac", queryEmbedding: queryEmb, limit: 5, policy: nil)
        XCTAssertFalse(hits.isEmpty)
        XCTAssertEqual(hits.first?.path, "/tmp/alpha.md")
        store.close()
    }

    private func makeStore() throws -> SQLiteStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-indexstore-\(UUID().uuidString)", isDirectory: true)
        tempDirs.append(dir)
        let store = SQLiteStore(paths: StorePaths(directoryURL: dir))
        try store.open()
        return store
    }
}

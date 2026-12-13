import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class IndexStore: @unchecked Sendable {
    private let store: SQLiteStore

    init(store: SQLiteStore) {
        self.store = store
    }

    func hasVec0() -> Bool { store.hasVec0() }

    func indexedFile(path: String) throws -> IndexedFileRow? {
        try store.withDatabase { db in
            let sql = """
            SELECT path, last_event_time, last_indexed_at, content_hash, file_size, chunk_count, status, skip_reason, error_message
            FROM indexed_files WHERE path = ? LIMIT 1;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, path)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return IndexedFileRow(
                path: columnText(stmt, 0) ?? path,
                lastEventTime: columnDoubleOptional(stmt, 1),
                lastIndexedAt: columnDoubleOptional(stmt, 2),
                contentHash: columnText(stmt, 3),
                fileSize: columnInt64Optional(stmt, 4),
                chunkCount: Int(sqlite3_column_int64(stmt, 5)),
                status: IndexFileStatus(rawValue: columnText(stmt, 6) ?? "failed") ?? .failed,
                skipReason: columnText(stmt, 7).flatMap(IndexSkipReason.init(rawValue:)),
                errorMessage: columnText(stmt, 8)
            )
        }
    }

    func upsertIndexedFile(_ row: IndexedFileRow) throws {
        try store.withDatabase { db in
            let sql = """
            INSERT INTO indexed_files(path,last_event_time,last_indexed_at,content_hash,file_size,chunk_count,status,skip_reason,error_message)
            VALUES(?,?,?,?,?,?,?,?,?)
            ON CONFLICT(path) DO UPDATE SET
              last_event_time=excluded.last_event_time,
              last_indexed_at=excluded.last_indexed_at,
              content_hash=excluded.content_hash,
              file_size=excluded.file_size,
              chunk_count=excluded.chunk_count,
              status=excluded.status,
              skip_reason=excluded.skip_reason,
              error_message=excluded.error_message;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, row.path)
            bindDoubleOptional(stmt, 2, row.lastEventTime)
            bindDoubleOptional(stmt, 3, row.lastIndexedAt)
            bindTextOptional(stmt, 4, row.contentHash)
            bindInt64Optional(stmt, 5, row.fileSize)
            sqlite3_bind_int64(stmt, 6, Int64(row.chunkCount))
            bindText(stmt, 7, row.status.rawValue)
            bindTextOptional(stmt, 8, row.skipReason?.rawValue)
            bindTextOptional(stmt, 9, row.errorMessage)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
        }
    }

    func deleteChunks(forPath path: String) throws {
        try store.withDatabase { db in
            try deleteChunks(db: db, path: path)
        }
    }

    func replaceChunks(forPath path: String, chunks: [IndexedChunk], embeddings: [[Float]], eventTime: Double?, contentHash: String, fileSize: Int64?) throws {
        guard chunks.count == embeddings.count else {
            throw SQLiteStoreError.stepFailed("chunks/embeddings count mismatch")
        }
        try store.withDatabase { db in
            try exec(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try deleteChunks(db: db, path: path)
                for (chunk, embedding) in zip(chunks, embeddings) {
                    let rowid = try insertChunk(db: db, chunk: chunk)
                    try insertFTS(db: db, rowid: rowid, chunk: chunk)
                    try insertVec(db: db, rowid: rowid, embedding: embedding)
                }
                let row = IndexedFileRow(
                    path: path,
                    lastEventTime: eventTime,
                    lastIndexedAt: Date().timeIntervalSince1970,
                    contentHash: contentHash,
                    fileSize: fileSize,
                    chunkCount: chunks.count,
                    status: .indexed,
                    skipReason: nil,
                    errorMessage: nil
                )
                try upsertIndexedFile(db: db, row: row)
                try exec(db: db, sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? exec(db: db, sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func markMissing(path: String, eventTime: Double?) throws {
        try store.withDatabase { db in
            try exec(db: db, sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try deleteChunks(db: db, path: path)
                try upsertIndexedFile(db: db, row: IndexedFileRow(path: path, lastEventTime: eventTime, lastIndexedAt: Date().timeIntervalSince1970, contentHash: nil, fileSize: nil, chunkCount: 0, status: .missing, skipReason: .missing, errorMessage: nil))
                try exec(db: db, sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? exec(db: db, sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func markSkipped(path: String, reason: IndexSkipReason, eventTime: Double?, fileSize: Int64? = nil) throws {
        try upsertIndexedFile(IndexedFileRow(path: path, lastEventTime: eventTime, lastIndexedAt: Date().timeIntervalSince1970, contentHash: nil, fileSize: fileSize, chunkCount: 0, status: .skipped, skipReason: reason, errorMessage: nil))
    }

    func markFailed(path: String, reason: String, eventTime: Double?) throws {
        try upsertIndexedFile(IndexedFileRow(path: path, lastEventTime: eventTime, lastIndexedAt: Date().timeIntervalSince1970, contentHash: nil, fileSize: nil, chunkCount: 0, status: .failed, skipReason: nil, errorMessage: reason))
    }

    func indexedChunkCount() throws -> Int {
        try store.withDatabase { db in try scalarInt(db: db, sql: "SELECT COUNT(*) FROM chunks;") }
    }

    func indexedFileCount() throws -> Int {
        try store.withDatabase { db in try scalarInt(db: db, sql: "SELECT COUNT(*) FROM indexed_files WHERE status='indexed';") }
    }

    func skippedCount() throws -> Int {
        try store.withDatabase { db in try scalarInt(db: db, sql: "SELECT COUNT(*) FROM indexed_files WHERE status='skipped';") }
    }

    func failedCount() throws -> Int {
        try store.withDatabase { db in try scalarInt(db: db, sql: "SELECT COUNT(*) FROM indexed_files WHERE status='failed';") }
    }

    func fetchChunks(forPath path: String) throws -> [IndexedChunk] {
        try store.withDatabase { db in
            let stmt = try prepare(db: db, sql: "SELECT path, chunk_index, start_offset, end_offset, text, text_hash, event_time, indexed_at FROM chunks WHERE path = ? ORDER BY chunk_index ASC;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, path)
            var out: [IndexedChunk] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(IndexedChunk(path: columnText(stmt, 0) ?? path, chunkIndex: Int(sqlite3_column_int64(stmt, 1)), startOffset: Int(sqlite3_column_int64(stmt, 2)), endOffset: Int(sqlite3_column_int64(stmt, 3)), text: columnText(stmt, 4) ?? "", textHash: columnText(stmt, 5) ?? "", eventTime: columnDoubleOptional(stmt, 6), indexedAt: sqlite3_column_double(stmt, 7)))
            }
            return out
        }
    }

    // MARK: - Hybrid search

    func search(query: String, queryEmbedding: [Float], limit: Int = 10, policy: WatchPolicy?) throws -> [SearchHit] {
        let fts = try searchFTS(query: query, limit: max(limit * 3, 20))
        let vec = try searchVector(embedding: queryEmbedding, limit: max(limit * 3, 20))
        let merged = Self.mergeRRF(fts: fts, vec: vec, limit: limit * 3)
        let filtered = merged.filter { hit in
            guard let policy else { return true }
            return policy.allows(path: hit.path)
        }
        return Array(filtered.prefix(limit))
    }

    func searchFTS(query: String, limit: Int) throws -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try store.withDatabase { db in
            let sql = """
            SELECT c.path, c.chunk_index, c.text, c.event_time, bm25(chunks_fts) AS rank
            FROM chunks_fts
            JOIN chunks c ON c.id = chunks_fts.rowid
            WHERE chunks_fts MATCH ?
            ORDER BY rank ASC
            LIMIT ?;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, ftsQuery(from: trimmed))
            sqlite3_bind_int(stmt, 2, Int32(limit))
            var hits: [SearchHit] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let bm25 = sqlite3_column_double(stmt, 4)
                let score = 1.0 / (1.0 + max(0.0, -bm25)) // bm25 is negative; closer to 0 is better
                hits.append(SearchHit(path: columnText(stmt, 0) ?? "", chunkIndex: Int(sqlite3_column_int64(stmt, 1)), text: columnText(stmt, 2) ?? "", eventTime: columnDoubleOptional(stmt, 3), score: score, source: "fts"))
            }
            return hits
        }
    }

    func searchVector(embedding: [Float], limit: Int) throws -> [SearchHit] {
        guard store.hasVec0() else { return [] }
        return try store.withDatabase { db in
            let sql = """
            SELECT c.path, c.chunk_index, c.text, c.event_time, v.distance
            FROM chunks_vec v
            JOIN chunks c ON c.id = v.chunk_rowid
            WHERE v.embedding MATCH ? AND k = ?
            ORDER BY v.distance ASC;
            """
            let stmt = try prepare(db: db, sql: sql)
            defer { sqlite3_finalize(stmt) }
            let blob = embedding.withUnsafeBytes { Data($0) }
            _ = blob.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, 1, raw.baseAddress, Int32(blob.count), SQLITE_TRANSIENT)
            }
            sqlite3_bind_int(stmt, 2, Int32(limit))
            var hits: [SearchHit] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let distance = sqlite3_column_double(stmt, 4)
                let score = 1.0 / (1.0 + max(0.0, distance))
                hits.append(SearchHit(path: columnText(stmt, 0) ?? "", chunkIndex: Int(sqlite3_column_int64(stmt, 1)), text: columnText(stmt, 2) ?? "", eventTime: columnDoubleOptional(stmt, 3), score: score, source: "vector"))
            }
            return hits
        }
    }

    static func mergeRRF(fts: [SearchHit], vec: [SearchHit], limit: Int, k: Double = 60.0) -> [SearchHit] {
        struct Key: Hashable { let path: String; let chunkIndex: Int }
        var scores: [Key: Double] = [:]
        var best: [Key: SearchHit] = [:]
        for (rank, hit) in fts.enumerated() {
            let key = Key(path: hit.path, chunkIndex: hit.chunkIndex)
            scores[key, default: 0] += 1.0 / (k + Double(rank + 1))
            if best[key] == nil { best[key] = hit }
        }
        for (rank, hit) in vec.enumerated() {
            let key = Key(path: hit.path, chunkIndex: hit.chunkIndex)
            scores[key, default: 0] += 1.0 / (k + Double(rank + 1))
            if let existing = best[key] {
                best[key] = SearchHit(path: existing.path, chunkIndex: existing.chunkIndex, text: existing.text, eventTime: existing.eventTime ?? hit.eventTime, score: scores[key] ?? existing.score, source: "hybrid")
            } else {
                best[key] = hit
            }
        }
        let merged = best.compactMap { key, hit -> SearchHit? in
            guard let score = scores[key] else { return nil }
            return SearchHit(path: hit.path, chunkIndex: hit.chunkIndex, text: hit.text, eventTime: hit.eventTime, score: score, source: scores[key] != nil && fts.contains(where: { $0.path == key.path && $0.chunkIndex == key.chunkIndex }) && vec.contains(where: { $0.path == key.path && $0.chunkIndex == key.chunkIndex }) ? "hybrid" : hit.source)
        }
        return merged.sorted { $0.score > $1.score }.prefix(limit).map { $0 }
    }

    // MARK: - Private DB helpers

    private func deleteChunks(db: OpaquePointer, path: String) throws {
        // Find rowids first for vec/fts cleanup.
        let ids = try chunkRowIDs(db: db, path: path)
        if !ids.isEmpty {
            for rowid in ids {
                try exec(db: db, sql: "DELETE FROM chunks_vec WHERE chunk_rowid = \(rowid);", tolerateError: true)
                try exec(db: db, sql: "INSERT INTO chunks_fts(chunks_fts, rowid, path, chunk_index, text) SELECT 'delete', id, path, CAST(chunk_index AS TEXT), text FROM chunks WHERE id = \(rowid);", tolerateError: true)
            }
        }
        let stmt = try prepare(db: db, sql: "DELETE FROM chunks WHERE path = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, path)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func chunkRowIDs(db: OpaquePointer, path: String) throws -> [Int64] {
        let stmt = try prepare(db: db, sql: "SELECT id FROM chunks WHERE path = ?;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, path)
        var ids: [Int64] = []
        while sqlite3_step(stmt) == SQLITE_ROW { ids.append(sqlite3_column_int64(stmt, 0)) }
        return ids
    }

    private func insertChunk(db: OpaquePointer, chunk: IndexedChunk) throws -> Int64 {
        let sql = """
        INSERT INTO chunks(path, chunk_index, start_offset, end_offset, text, text_hash, event_time, indexed_at)
        VALUES(?,?,?,?,?,?,?,?);
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, chunk.path)
        sqlite3_bind_int64(stmt, 2, Int64(chunk.chunkIndex))
        sqlite3_bind_int64(stmt, 3, Int64(chunk.startOffset))
        sqlite3_bind_int64(stmt, 4, Int64(chunk.endOffset))
        bindText(stmt, 5, chunk.text)
        bindText(stmt, 6, chunk.textHash)
        bindDoubleOptional(stmt, 7, chunk.eventTime)
        sqlite3_bind_double(stmt, 8, chunk.indexedAt)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
        return sqlite3_last_insert_rowid(db)
    }

    private func insertFTS(db: OpaquePointer, rowid: Int64, chunk: IndexedChunk) throws {
        let sql = "INSERT INTO chunks_fts(rowid, path, chunk_index, text) VALUES(?, ?, ?, ?);"
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, rowid)
        bindText(stmt, 2, chunk.path)
        bindText(stmt, 3, String(chunk.chunkIndex))
        bindText(stmt, 4, chunk.text)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func insertVec(db: OpaquePointer, rowid: Int64, embedding: [Float]) throws {
        guard store.hasVec0() else { return }
        let sql = "INSERT INTO chunks_vec(chunk_rowid, embedding) VALUES(?, ?);"
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, rowid)
        let blob = embedding.withUnsafeBytes { Data($0) }
        _ = blob.withUnsafeBytes { raw in
            sqlite3_bind_blob(stmt, 2, raw.baseAddress, Int32(blob.count), SQLITE_TRANSIENT)
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func upsertIndexedFile(db: OpaquePointer, row: IndexedFileRow) throws {
        let sql = """
        INSERT INTO indexed_files(path,last_event_time,last_indexed_at,content_hash,file_size,chunk_count,status,skip_reason,error_message)
        VALUES(?,?,?,?,?,?,?,?,?)
        ON CONFLICT(path) DO UPDATE SET
          last_event_time=excluded.last_event_time,
          last_indexed_at=excluded.last_indexed_at,
          content_hash=excluded.content_hash,
          file_size=excluded.file_size,
          chunk_count=excluded.chunk_count,
          status=excluded.status,
          skip_reason=excluded.skip_reason,
          error_message=excluded.error_message;
        """
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, row.path)
        bindDoubleOptional(stmt, 2, row.lastEventTime)
        bindDoubleOptional(stmt, 3, row.lastIndexedAt)
        bindTextOptional(stmt, 4, row.contentHash)
        bindInt64Optional(stmt, 5, row.fileSize)
        sqlite3_bind_int64(stmt, 6, Int64(row.chunkCount))
        bindText(stmt, 7, row.status.rawValue)
        bindTextOptional(stmt, 8, row.skipReason?.rawValue)
        bindTextOptional(stmt, 9, row.errorMessage)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(err(db)) }
    }

    private func prepare(db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SQLiteStoreError.prepareFailed(err(db))
        }
        return stmt
    }

    private func exec(db: OpaquePointer, sql: String, tolerateError: Bool = false) throws {
        var errMsg: UnsafeMutablePointer<Int8>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? err(db)
            if let errMsg { sqlite3_free(errMsg) }
            if !tolerateError { throw SQLiteStoreError.stepFailed(msg) }
        }
    }

    private func scalarInt(db: OpaquePointer, sql: String) throws -> Int {
        let stmt = try prepare(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func err(_ db: OpaquePointer) -> String { String(cString: sqlite3_errmsg(db)) }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
    }
    private func bindTextOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value { bindText(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }
    private func bindInt64Optional(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64?) {
        if let value { sqlite3_bind_int64(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }
    private func bindDoubleOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }
    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }
    private func columnInt64Optional(_ stmt: OpaquePointer, _ index: Int32) -> Int64? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return sqlite3_column_int64(stmt, index)
    }
    private func columnDoubleOptional(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return sqlite3_column_double(stmt, index)
    }

    private func ftsQuery(from text: String) -> String {
        let stop: Set<String> = ["a","an","the","what","did","i","do","my","me","is","was","were","in","on","for","to","of","and","or","how","show","tell","about","with","from","that","this","it","last","full","give","find","commit","committed","change","changed","recent","recently","file","files"]
        let raw = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        var tokens = raw.map(String.init).filter { $0.count > 1 && !stop.contains($0) }
        if tokens.isEmpty { tokens = raw.map(String.init).filter { !$0.isEmpty } }
        if tokens.isEmpty { return "\"\(text.replacingOccurrences(of: "\"", with: ""))\"" }
        func stem(_ t: String) -> String {
            var s = t
            if s.hasSuffix("ing") && s.count > 5 { s = String(s.dropLast(3)) }
            else if s.hasSuffix("ed") && s.count > 4 { s = String(s.dropLast(2)) }
            else if s.hasSuffix("s") && !s.hasSuffix("ss") && s.count > 4 { s = String(s.dropLast(1)) }
            return s
        }
        return tokens.map { "\"\(stem(String($0)))\"*" }.joined(separator: " AND ")
    }
}

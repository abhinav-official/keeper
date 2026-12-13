import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// sqlite-vec (pinned v0.1.6 amalgamation) init symbol from keeper_sqlite_vec.c.
// Returns SQLITE_OK on success.
@_silgen_name("keeper_sqlite_vec_init")
private func keeper_sqlite_vec_init(_ db: OpaquePointer?) -> Int32

enum SQLiteStoreError: Error, LocalizedError, Equatable {
    case openFailed(String)
    case pragmaFailed(String)
    case migrationFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case transactionFailed(String)
    case backupFailed(String)
    case closed

    var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "SQLite open failed: \(msg)"
        case .pragmaFailed(let msg): return "SQLite pragma failed: \(msg)"
        case .migrationFailed(let msg): return "SQLite migration failed: \(msg)"
        case .prepareFailed(let msg): return "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): return "SQLite step failed: \(msg)"
        case .transactionFailed(let msg): return "SQLite transaction failed: \(msg)"
        case .backupFailed(let msg): return "SQLite backup failed: \(msg)"
        case .closed: return "SQLite store is closed"
        }
    }
}

final class SQLiteStore: @unchecked Sendable {
    let paths: StorePaths
    private let queue: DispatchQueue
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var db: OpaquePointer?
    private var isOpenFlag = false
    private(set) var sqliteVecAvailable: Bool = false
    private(set) var sqliteVecError: String?

    // sqlite-vec is initialized per-connection in open().

    init(paths: StorePaths, queueLabel: String = "keeper.store.db") {
        self.paths = paths
        self.queue = DispatchQueue(label: queueLabel)
        queue.setSpecific(key: queueKey, value: 1)
    }

    deinit {
        if isOpenFlag {
            if DispatchQueue.getSpecific(key: queueKey) != nil {
                sqlite3_close(db)
                db = nil
                isOpenFlag = false
            } else {
                queue.sync {
                    sqlite3_close(db)
                    db = nil
                    isOpenFlag = false
                }
            }
        }
    }

    func open() throws {
        try sync {
            guard !isOpenFlag else { return }
            try paths.ensureDirectoryExists()

            var handle: OpaquePointer?
            let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
            let result = sqlite3_open_v2(paths.databaseURL.path, &handle, flags, nil)
            guard result == SQLITE_OK, let handle else {
                let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
                if let handle { sqlite3_close(handle) }
                throw SQLiteStoreError.openFailed(msg)
            }
            db = handle
            isOpenFlag = true

            do {
                try applyPragmas()
                // Initialize sqlite-vec on this connection (pinned v0.1.6). Must happen before vec0 table creation.
                let vecRc = keeper_sqlite_vec_init(handle)
                if vecRc != SQLITE_OK {
                    NSLog("Keeper: sqlite3_vec_init returned \(vecRc)")
                }
                try runMigrations()
            } catch {
                sqlite3_close(handle)
                db = nil
                isOpenFlag = false
                throw error
            }

            // sqlite-vec / vec0 is required for S5 indexing but must not break S1-S4 store/watcher.
            do {
                try ensureVec0Table()
                sqliteVecAvailable = true
                sqliteVecError = nil
            } catch {
                sqliteVecAvailable = false
                sqliteVecError = String(describing: error)
                NSLog("Keeper: sqlite-vec unavailable; index disabled: \(error)")
            }
        }
    }

    func close() {
        sync {
            guard isOpenFlag else { return }
            sqlite3_close(db)
            db = nil
            isOpenFlag = false
        }
    }

    func closeWithoutFlushForTesting() {
        // Simulates abrupt loss of process after a committed state; callers must not use for normal shutdown.
        close()
    }

    var isOpen: Bool {
        sync { isOpenFlag }
    }

    func journalMode() throws -> String {
        try sync {
            try requireOpen()
            return try scalarString(sql: "PRAGMA journal_mode;") ?? ""
        }
    }

    func tableExists(_ name: String) throws -> Bool {
        try sync {
            try requireOpen()
            let stmt = try prepare(sql: "SELECT name FROM sqlite_master WHERE type='table' AND name = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, name)
            return sqlite3_step(stmt) == SQLITE_ROW
        }
    }

    func eventCount() throws -> Int {
        try sync {
            try requireOpen()
            return try scalarInt(sql: "SELECT COUNT(*) FROM events;")
        }
    }

    func noiseCount() throws -> Int {
        try sync {
            try requireOpen()
            return try scalarInt(sql: "SELECT COUNT(*) FROM noise_counts;")
        }
    }

    func fetchEvents(limit: Int = 500) throws -> [EventRow] {
        try sync {
            try requireOpen()
            let sql = """
            SELECT id, path, event_time, event_kind, size_bytes_after, size_change, app_name, recorded_at
            FROM events
            ORDER BY event_time DESC, rowid DESC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))

            var rows: [EventRow] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(EventRow(
                    id: columnText(stmt, 0) ?? "",
                    path: columnText(stmt, 1) ?? "",
                    eventTime: sqlite3_column_double(stmt, 2),
                    eventKind: columnText(stmt, 3) ?? "",
                    sizeBytesAfter: columnInt64Optional(stmt, 4),
                    sizeChange: columnInt64Optional(stmt, 5),
                    appName: columnText(stmt, 6),
                    recordedAt: sqlite3_column_double(stmt, 7)
                ))
            }
            return rows
        }
    }

    func fetchNoiseCounts(limit: Int = 500) throws -> [NoiseCountRow] {
        try sync {
            try requireOpen()
            let sql = """
            SELECT rule_id, rule_name, event_time, count, recorded_at
            FROM noise_counts
            ORDER BY event_time DESC, id DESC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))

            var rows: [NoiseCountRow] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(NoiseCountRow(
                    ruleID: columnText(stmt, 0) ?? "",
                    ruleName: columnText(stmt, 1) ?? "",
                    eventTime: sqlite3_column_double(stmt, 2),
                    count: Int(sqlite3_column_int64(stmt, 3)),
                    recordedAt: sqlite3_column_double(stmt, 4)
                ))
            }
            return rows
        }
    }

    func insertBatch(events: [EventRow], noiseCounts: [NoiseCountRow]) throws {
        guard !events.isEmpty || !noiseCounts.isEmpty else { return }
        try sync {
            try requireOpen()
            try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try insertEvents(events)
                try insertNoiseCounts(noiseCounts)
                try execute(sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? execute(sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func checkpoint(mode: Int32 = SQLITE_CHECKPOINT_PASSIVE) throws {
        try sync {
            try requireOpen()
            let result = sqlite3_wal_checkpoint_v2(db, nil, mode, nil, nil)
            guard result == SQLITE_OK else {
                throw SQLiteStoreError.pragmaFailed(errorMessage())
            }
        }
    }

    func backup() throws {
        try sync {
            try requireOpen()
            try paths.ensureDirectoryExists()
            let fm = FileManager.default
            let backupURL = paths.backupURL
            let tempURL = backupURL.deletingLastPathComponent().appendingPathComponent(backupURL.lastPathComponent + ".tmp")

            if fm.fileExists(atPath: tempURL.path) {
                try fm.removeItem(at: tempURL)
            }

            var dest: OpaquePointer?
            let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
            let openResult = sqlite3_open_v2(tempURL.path, &dest, flags, nil)
            guard openResult == SQLITE_OK, let dest else {
                let msg = dest.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
                if let dest { sqlite3_close(dest) }
                throw SQLiteStoreError.backupFailed(msg)
            }

            let backupObj = sqlite3_backup_init(dest, "main", db, "main")
            guard let backupObj else {
                let msg = String(cString: sqlite3_errmsg(dest))
                sqlite3_close(dest)
                throw SQLiteStoreError.backupFailed(msg)
            }

            let stepResult = sqlite3_backup_step(backupObj, -1)
            let finishResult = sqlite3_backup_finish(backupObj)
            let closeResult = sqlite3_close(dest)

            guard stepResult == SQLITE_DONE else {
                try? fm.removeItem(at: tempURL)
                throw SQLiteStoreError.backupFailed("backup step failed: \(stepResult)")
            }
            guard finishResult == SQLITE_OK else {
                try? fm.removeItem(at: tempURL)
                throw SQLiteStoreError.backupFailed("backup finish failed: \(finishResult)")
            }
            guard closeResult == SQLITE_OK else {
                try? fm.removeItem(at: tempURL)
                throw SQLiteStoreError.backupFailed("backup close failed: \(closeResult)")
            }

            if fm.fileExists(atPath: backupURL.path) {
                _ = try fm.replaceItemAt(backupURL, withItemAt: tempURL)
            } else {
                try fm.moveItem(at: tempURL, to: backupURL)
            }
        }
    }

    // MARK: - Index support

    func withDatabase<T>(_ work: (OpaquePointer) throws -> T) throws -> T {
        try sync {
            try requireOpen()
            guard let db else { throw SQLiteStoreError.closed }
            return try work(db)
        }
    }

    func hasFTS5() throws -> Bool {
        try withDatabase { db in
            var stmt: OpaquePointer?
            let sql = "SELECT 1 FROM pragma_compile_options WHERE compile_options='ENABLE_FTS5' LIMIT 1;"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW { return true }
            // FTS5 may be built in without appearing in compile_options on some builds; probe by creating a temp table.
            var err: UnsafeMutablePointer<Int8>?
            let probe = "CREATE VIRTUAL TABLE IF NOT EXISTS temp.__fts5_probe USING fts5(x); DROP TABLE IF EXISTS temp.__fts5_probe;"
            let rc = sqlite3_exec(db, probe, nil, nil, &err)
            if let err { sqlite3_free(err) }
            return rc == SQLITE_OK
        }
    }

    func hasVec0() -> Bool { sync { sqliteVecAvailable } }

    func distinctIndexedCandidatePaths(limit: Int = 5000) throws -> [String] {
        try sync {
            try requireOpen()
            let sql = """
            SELECT path FROM events
            GROUP BY path
            ORDER BY MAX(event_time) DESC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))
            var paths: [String] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let p = columnText(stmt, 0) { paths.append(p) }
            }
            return paths
        }
    }

    func latestEventTimeByPath() throws -> [String: Double] {
        try sync {
            try requireOpen()
            let stmt = try prepare(sql: "SELECT path, MAX(event_time) FROM events GROUP BY path;")
            defer { sqlite3_finalize(stmt) }
            var map: [String: Double] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let p = columnText(stmt, 0) {
                    map[p] = sqlite3_column_double(stmt, 1)
                }
            }
            return map
        }
    }

    // MARK: - Conversations (S12)

    func createConversation(_ summary: ConversationSummary) throws {
        try sync {
            try requireOpen()
            let sql = """
            INSERT INTO conversations (id, title, created_at, updated_at, last_message_at, is_deleted)
            VALUES (?, ?, ?, ?, ?, 0);
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, summary.id)
            bindText(stmt, 2, summary.title)
            sqlite3_bind_double(stmt, 3, summary.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 4, summary.updatedAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 5, summary.lastMessageAt.timeIntervalSince1970)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }
        }
    }

    func upsertConversationSummary(_ summary: ConversationSummary) throws {
        try sync {
            try requireOpen()
            let sql = """
            INSERT INTO conversations (id, title, created_at, updated_at, last_message_at, is_deleted)
            VALUES (?, ?, ?, ?, ?, 0)
            ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                updated_at = excluded.updated_at,
                last_message_at = excluded.last_message_at,
                is_deleted = 0;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, summary.id)
            bindText(stmt, 2, summary.title)
            sqlite3_bind_double(stmt, 3, summary.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 4, summary.updatedAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 5, summary.lastMessageAt.timeIntervalSince1970)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }
        }
    }

    func fetchConversationSummaries(limit: Int = 200) throws -> [ConversationSummary] {
        try sync {
            try requireOpen()
            let sql = """
            SELECT id, title, created_at, updated_at, last_message_at
            FROM conversations
            WHERE is_deleted = 0
            ORDER BY last_message_at DESC, updated_at DESC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(max(0, limit)))
            var rows: [ConversationSummary] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(ConversationSummary(
                    id: columnText(stmt, 0) ?? "",
                    title: columnText(stmt, 1) ?? "New conversation",
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3)),
                    lastMessageAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
                ))
            }
            return rows
        }
    }

    func fetchConversationMessages(conversationID: String, limit: Int = 500) throws -> [ConversationMessageRecord] {
        try sync {
            try requireOpen()
            let sql = """
            SELECT id, conversation_id, role, kind, text, created_at, seq
            FROM conversation_messages
            WHERE conversation_id = ?
            ORDER BY seq ASC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, conversationID)
            sqlite3_bind_int(stmt, 2, Int32(max(0, limit)))
            var rows: [ConversationMessageRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let messageID = columnText(stmt, 0) ?? ""
                let roleRaw = columnText(stmt, 2) ?? "user"
                let kindRaw = columnText(stmt, 3) ?? "normal"
                let citations = try fetchCitationRecords(messageID: messageID)
                rows.append(ConversationMessageRecord(
                    id: messageID,
                    conversationID: columnText(stmt, 1) ?? conversationID,
                    role: ConversationMessage.Role(rawValue: roleRaw) ?? .user,
                    kind: Self.conversationKind(from: kindRaw),
                    text: columnText(stmt, 4) ?? "",
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
                    seq: Int(sqlite3_column_int64(stmt, 6)),
                    citations: citations
                ))
            }
            return rows
        }
    }

    func appendConversationMessages(conversationID: String, title: String, createdAt: Date, messages: [ConversationMessageRecord]) throws {
        guard !messages.isEmpty else { return }
        try sync {
            try requireOpen()
            try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                let now = messages.map(\.createdAt.timeIntervalSince1970).max() ?? Date().timeIntervalSince1970
                let summarySQL = """
                INSERT INTO conversations (id, title, created_at, updated_at, last_message_at, is_deleted)
                VALUES (?, ?, ?, ?, ?, 0)
                ON CONFLICT(id) DO UPDATE SET
                    title = CASE WHEN conversations.title = 'New conversation' THEN excluded.title ELSE conversations.title END,
                    updated_at = excluded.updated_at,
                    last_message_at = excluded.last_message_at,
                    is_deleted = 0;
                """
                let summaryStmt = try prepare(sql: summarySQL)
                defer { sqlite3_finalize(summaryStmt) }
                bindText(summaryStmt, 1, conversationID)
                bindText(summaryStmt, 2, title)
                sqlite3_bind_double(summaryStmt, 3, createdAt.timeIntervalSince1970)
                sqlite3_bind_double(summaryStmt, 4, now)
                sqlite3_bind_double(summaryStmt, 5, now)
                guard sqlite3_step(summaryStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }

                let msgSQL = """
                INSERT OR REPLACE INTO conversation_messages (id, conversation_id, role, kind, text, created_at, seq)
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """
                let msgStmt = try prepare(sql: msgSQL)
                defer { sqlite3_finalize(msgStmt) }
                let citationSQL = """
                INSERT OR REPLACE INTO conversation_citations
                (id, message_id, kind, path, display_title, event_date_text, snippet, source_ref, ordinal)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
                """
                let citationStmt = try prepare(sql: citationSQL)
                defer { sqlite3_finalize(citationStmt) }

                for message in messages {
                    sqlite3_reset(msgStmt)
                    sqlite3_clear_bindings(msgStmt)
                    bindText(msgStmt, 1, message.id)
                    bindText(msgStmt, 2, conversationID)
                    bindText(msgStmt, 3, message.role.rawValue)
                    bindText(msgStmt, 4, Self.conversationKindString(message.kind))
                    bindText(msgStmt, 5, message.text)
                    sqlite3_bind_double(msgStmt, 6, message.createdAt.timeIntervalSince1970)
                    sqlite3_bind_int64(msgStmt, 7, Int64(message.seq))
                    guard sqlite3_step(msgStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }

                    for citation in message.citations {
                        sqlite3_reset(citationStmt)
                        sqlite3_clear_bindings(citationStmt)
                        bindText(citationStmt, 1, citation.id)
                        bindText(citationStmt, 2, message.id)
                        bindText(citationStmt, 3, citation.kind.rawValue)
                        bindTextOptional(citationStmt, 4, citation.path)
                        bindText(citationStmt, 5, citation.displayTitle)
                        bindText(citationStmt, 6, citation.eventDateText)
                        bindText(citationStmt, 7, citation.snippet)
                        bindText(citationStmt, 8, citation.sourceRef)
                        sqlite3_bind_int64(citationStmt, 9, Int64(citation.ordinal))
                        guard sqlite3_step(citationStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }
                    }
                }

                try execute(sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? execute(sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func deleteConversation(conversationID: String) throws {
        try sync {
            try requireOpen()
            let stmt = try prepare(sql: "UPDATE conversations SET is_deleted = 1, updated_at = ? WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
            bindText(stmt, 2, conversationID)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }
        }
    }

    func deleteConversationMessage(messageID: String) throws {
        try sync {
            try requireOpen()
            try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                let cStmt = try prepare(sql: "DELETE FROM conversation_citations WHERE message_id = ?;")
                defer { sqlite3_finalize(cStmt) }
                bindText(cStmt, 1, messageID)
                guard sqlite3_step(cStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }

                let mStmt = try prepare(sql: "DELETE FROM conversation_messages WHERE id = ?;")
                defer { sqlite3_finalize(mStmt) }
                bindText(mStmt, 1, messageID)
                guard sqlite3_step(mStmt) == SQLITE_DONE else { throw SQLiteStoreError.stepFailed(errorMessage()) }
                try execute(sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? execute(sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    private func fetchCitationRecords(messageID: String) throws -> [CitationRecord] {
        let sql = """
        SELECT id, message_id, kind, path, display_title, event_date_text, snippet, source_ref, ordinal
        FROM conversation_citations
        WHERE message_id = ?
        ORDER BY ordinal ASC;
        """
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, messageID)
        var rows: [CitationRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let kindRaw = columnText(stmt, 2) ?? CitationKind.file.rawValue
            let kind = CitationKind(rawValue: kindRaw) ?? .file
            rows.append(CitationRecord(
                id: columnText(stmt, 0) ?? UUID().uuidString,
                messageID: columnText(stmt, 1) ?? messageID,
                kind: kind,
                path: columnText(stmt, 3),
                displayTitle: columnText(stmt, 4) ?? "",
                eventDateText: columnText(stmt, 5) ?? "",
                snippet: columnText(stmt, 6) ?? "",
                sourceRef: columnText(stmt, 7) ?? "",
                ordinal: Int(sqlite3_column_int64(stmt, 8))
            ))
        }
        return rows
    }

    private static func conversationKindString(_ kind: ConversationMessage.Kind) -> String {
        switch kind {
        case .normal: return "normal"
        case .noRecord: return "noRecord"
        case .failure: return "failure"
        case .unavailable: return "unavailable"
        }
    }

    private static func conversationKind(from raw: String) -> ConversationMessage.Kind {
        switch raw {
        case "noRecord": return .noRecord
        case "failure": return .failure
        case "unavailable": return .unavailable
        default: return .normal
        }
    }

    private func ensureVec0Table() throws {
        guard let db else { throw SQLiteStoreError.closed }
        var err: UnsafeMutablePointer<Int8>?
        let rc = sqlite3_exec(db, StoreSchema.vec0MigrationSQL, nil, nil, &err)
        if rc != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? errorMessage()
            if let err { sqlite3_free(err) }
            throw SQLiteStoreError.migrationFailed("vec0: \(message)")
        }
    }

    // MARK: - System snapshots (S10b)

    func insertSystemSnapshot(_ row: SystemSnapshotRow, topApps: [SystemSnapshotTopAppRow]) throws {
        try sync {
            try requireOpen()
            try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                let sql = """
                INSERT INTO system_snapshots
                (captured_at, ram_used_bytes, ram_total_bytes, cpu_percent, cpu_sample_seconds, disk_available_bytes, disk_total_bytes, top_apps_status)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                """
                let stmt = try prepare(sql: sql)
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_double(stmt, 1, row.capturedAt)
                sqlite3_bind_int64(stmt, 2, row.ramUsedBytes)
                sqlite3_bind_int64(stmt, 3, row.ramTotalBytes)
                sqlite3_bind_double(stmt, 4, row.cpuPercent)
                sqlite3_bind_double(stmt, 5, row.cpuSampleSeconds)
                sqlite3_bind_int64(stmt, 6, row.diskAvailableBytes)
                sqlite3_bind_int64(stmt, 7, row.diskTotalBytes)
                bindText(stmt, 8, row.topAppsStatus.rawValue)
                guard sqlite3_step(stmt) == SQLITE_DONE else {
                    throw SQLiteStoreError.stepFailed(errorMessage())
                }
                let snapshotID = sqlite3_last_insert_rowid(db)
                try insertSystemSnapshotTopApps(snapshotID: snapshotID, topApps: topApps)
                try execute(sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? execute(sql: "ROLLBACK TRANSACTION;")
                throw error
            }
        }
    }

    func fetchLatestSystemSnapshot() throws -> SystemSnapshotRecord? {
        try sync {
            try requireOpen()
            let sql = """
            SELECT id, captured_at, ram_used_bytes, ram_total_bytes, cpu_percent, cpu_sample_seconds, disk_available_bytes, disk_total_bytes, top_apps_status
            FROM system_snapshots
            ORDER BY captured_at DESC, id DESC
            LIMIT 1;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            let base = snapshotRecordBase(from: stmt)
            let apps = try fetchSystemSnapshotTopApps(snapshotID: base.id)
            return SystemSnapshotRecord(
                id: base.id,
                capturedAt: base.capturedAt,
                ramUsedBytes: base.ramUsedBytes,
                ramTotalBytes: base.ramTotalBytes,
                cpuPercent: base.cpuPercent,
                cpuSampleSeconds: base.cpuSampleSeconds,
                diskAvailableBytes: base.diskAvailableBytes,
                diskTotalBytes: base.diskTotalBytes,
                topAppsStatus: base.topAppsStatus,
                topApps: apps
            )
        }
    }

    func fetchSystemSnapshots(from start: Double? = nil, to end: Double? = nil, limit: Int = 10) throws -> [SystemSnapshotRecord] {
        try sync {
            try requireOpen()
            var clauses: [String] = []
            if start != nil { clauses.append("captured_at >= ?") }
            if end != nil { clauses.append("captured_at <= ?") }
            let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
            let sql = """
            SELECT id, captured_at, ram_used_bytes, ram_total_bytes, cpu_percent, cpu_sample_seconds, disk_available_bytes, disk_total_bytes, top_apps_status
            FROM system_snapshots
            \(whereSQL)
            ORDER BY captured_at DESC, id DESC
            LIMIT ?;
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            var bindIndex: Int32 = 1
            if let start { sqlite3_bind_double(stmt, bindIndex, start); bindIndex += 1 }
            if let end { sqlite3_bind_double(stmt, bindIndex, end); bindIndex += 1 }
            sqlite3_bind_int(stmt, bindIndex, Int32(max(0, limit)))

            var rows: [(id: Int64, capturedAt: Double, ramUsedBytes: Int64, ramTotalBytes: Int64, cpuPercent: Double, cpuSampleSeconds: Double, diskAvailableBytes: Int64, diskTotalBytes: Int64, topAppsStatus: SystemSnapshotTopAppsStatus)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(snapshotRecordBase(from: stmt))
            }
            return try rows.map { base in
                let apps = try fetchSystemSnapshotTopApps(snapshotID: base.id)
                return SystemSnapshotRecord(
                    id: base.id,
                    capturedAt: base.capturedAt,
                    ramUsedBytes: base.ramUsedBytes,
                    ramTotalBytes: base.ramTotalBytes,
                    cpuPercent: base.cpuPercent,
                    cpuSampleSeconds: base.cpuSampleSeconds,
                    diskAvailableBytes: base.diskAvailableBytes,
                    diskTotalBytes: base.diskTotalBytes,
                    topAppsStatus: base.topAppsStatus,
                    topApps: apps
                )
            }
        }
    }

    func pruneSystemSnapshots(olderThan cutoff: Double, keepLast: Int = 9000) throws -> Int {
        try sync {
            try requireOpen()
            let before = try scalarInt(sql: "SELECT COUNT(*) FROM system_snapshots;")
            let sql = """
            DELETE FROM system_snapshots
            WHERE captured_at < ?
               OR id NOT IN (
                    SELECT id FROM system_snapshots
                    ORDER BY captured_at DESC, id DESC
                    LIMIT ?
               );
            """
            let stmt = try prepare(sql: sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, cutoff)
            sqlite3_bind_int64(stmt, 2, Int64(max(0, keepLast)))
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw SQLiteStoreError.stepFailed(errorMessage())
            }
            let after = try scalarInt(sql: "SELECT COUNT(*) FROM system_snapshots;")
            return max(0, before - after)
        }
    }

    func systemSnapshotCount() throws -> Int {
        try sync {
            try requireOpen()
            return try scalarInt(sql: "SELECT COUNT(*) FROM system_snapshots;")
        }
    }

    func systemSnapshotTopAppCount() throws -> Int {
        try sync {
            try requireOpen()
            return try scalarInt(sql: "SELECT COUNT(*) FROM system_snapshot_top_apps;")
        }
    }

    private func insertSystemSnapshotTopApps(snapshotID: Int64, topApps: [SystemSnapshotTopAppRow]) throws {
        guard !topApps.isEmpty else { return }
        let sql = """
        INSERT INTO system_snapshot_top_apps (snapshot_id, rank, app_name, measure, measure_value_bytes)
        VALUES (?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }
        for app in topApps {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_int64(stmt, 1, snapshotID)
            sqlite3_bind_int(stmt, 2, Int32(app.rank))
            bindText(stmt, 3, app.appName)
            bindText(stmt, 4, app.measure)
            sqlite3_bind_int64(stmt, 5, app.measureValueBytes)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw SQLiteStoreError.stepFailed(errorMessage())
            }
        }
    }

    private func snapshotRecordBase(from stmt: OpaquePointer) -> (id: Int64, capturedAt: Double, ramUsedBytes: Int64, ramTotalBytes: Int64, cpuPercent: Double, cpuSampleSeconds: Double, diskAvailableBytes: Int64, diskTotalBytes: Int64, topAppsStatus: SystemSnapshotTopAppsStatus) {
        let statusRaw = columnText(stmt, 8) ?? "ok"
        let status = SystemSnapshotTopAppsStatus(rawValue: statusRaw) ?? .ok
        return (
            id: sqlite3_column_int64(stmt, 0),
            capturedAt: sqlite3_column_double(stmt, 1),
            ramUsedBytes: sqlite3_column_int64(stmt, 2),
            ramTotalBytes: sqlite3_column_int64(stmt, 3),
            cpuPercent: sqlite3_column_double(stmt, 4),
            cpuSampleSeconds: sqlite3_column_double(stmt, 5),
            diskAvailableBytes: sqlite3_column_int64(stmt, 6),
            diskTotalBytes: sqlite3_column_int64(stmt, 7),
            topAppsStatus: status
        )
    }

    private func fetchSystemSnapshotTopApps(snapshotID: Int64) throws -> [SystemSnapshotTopAppRecord] {
        let sql = """
        SELECT snapshot_id, rank, app_name, measure, measure_value_bytes
        FROM system_snapshot_top_apps
        WHERE snapshot_id = ?
        ORDER BY rank ASC;
        """
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, snapshotID)
        var rows: [SystemSnapshotTopAppRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(SystemSnapshotTopAppRecord(
                snapshotID: sqlite3_column_int64(stmt, 0),
                rank: Int(sqlite3_column_int64(stmt, 1)),
                appName: columnText(stmt, 2) ?? "",
                measure: columnText(stmt, 3) ?? SystemSnapshotTopAppRow.rssMeasure,
                measureValueBytes: sqlite3_column_int64(stmt, 4)
            ))
        }
        return rows
    }

    // MARK: - Private

    private func sync<T>(_ work: () throws -> T) rethrows -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return try work()
        }
        return try queue.sync(execute: work)
    }

    private func requireOpen() throws {
        guard isOpenFlag, db != nil else { throw SQLiteStoreError.closed }
    }

    private func applyPragmas() throws {
        let mode = try scalarString(sql: "PRAGMA journal_mode=WAL;")
        guard mode?.lowercased() == "wal" else {
            throw SQLiteStoreError.pragmaFailed("journal_mode was not wal (got \(mode ?? "nil"))")
        }
        try execute(sql: "PRAGMA synchronous=NORMAL;")
        try execute(sql: "PRAGMA foreign_keys=ON;")
        try execute(sql: "PRAGMA busy_timeout=5000;")
    }

    private func runMigrations() throws {
        try execute(sql: "CREATE TABLE IF NOT EXISTS schema_migrations (version INTEGER PRIMARY KEY, applied_at REAL NOT NULL);")
        let applied = try appliedVersions()
        let versions = StoreSchema.migrations.keys.sorted()
        for version in versions {
            guard !applied.contains(version) else { continue }
            guard let sql = StoreSchema.migrations[version] else { continue }
            try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
            do {
                try execute(sql: sql)
                try execute(sql: "INSERT INTO schema_migrations(version, applied_at) VALUES (\(version), \(Date().timeIntervalSince1970));")
                try execute(sql: "COMMIT TRANSACTION;")
            } catch {
                _ = try? execute(sql: "ROLLBACK TRANSACTION;")
                throw SQLiteStoreError.migrationFailed("v\(version): \(error)")
            }
        }
    }

    private func appliedVersions() throws -> Set<Int> {
        let stmt = try prepare(sql: "SELECT version FROM schema_migrations;")
        defer { sqlite3_finalize(stmt) }
        var versions: Set<Int> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            versions.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return versions
    }

    private func insertEvents(_ events: [EventRow]) throws {
        guard !events.isEmpty else { return }
        let sql = """
        INSERT OR REPLACE INTO events
        (id, path, event_time, event_kind, size_bytes_after, size_change, app_name, recorded_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }

        for row in events {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bindText(stmt, 1, row.id)
            bindText(stmt, 2, row.path)
            sqlite3_bind_double(stmt, 3, row.eventTime)
            bindText(stmt, 4, row.eventKind)
            bindInt64Optional(stmt, 5, row.sizeBytesAfter)
            bindInt64Optional(stmt, 6, row.sizeChange)
            bindTextOptional(stmt, 7, row.appName)
            sqlite3_bind_double(stmt, 8, row.recordedAt)
            let result = sqlite3_step(stmt)
            guard result == SQLITE_DONE else {
                throw SQLiteStoreError.stepFailed(errorMessage())
            }
        }
    }

    private func insertNoiseCounts(_ rows: [NoiseCountRow]) throws {
        guard !rows.isEmpty else { return }
        let sql = """
        INSERT INTO noise_counts (rule_id, rule_name, event_time, count, recorded_at)
        VALUES (?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }

        for row in rows {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bindText(stmt, 1, row.ruleID)
            bindText(stmt, 2, row.ruleName)
            sqlite3_bind_double(stmt, 3, row.eventTime)
            sqlite3_bind_int64(stmt, 4, Int64(row.count))
            sqlite3_bind_double(stmt, 5, row.recordedAt)
            let result = sqlite3_step(stmt)
            guard result == SQLITE_DONE else {
                throw SQLiteStoreError.stepFailed(errorMessage())
            }
        }
    }

    private func prepare(sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let result = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard result == SQLITE_OK, let stmt else {
            throw SQLiteStoreError.prepareFailed(errorMessage())
        }
        return stmt
    }

    private func execute(sql: String) throws {
        var errorPointer: UnsafeMutablePointer<Int8>?
        let result = sqlite3_exec(db, sql, nil, nil, &errorPointer)
        if result != SQLITE_OK {
            let message = errorPointer.map { String(cString: $0) } ?? errorMessage()
            if let errorPointer { sqlite3_free(errorPointer) }
            throw SQLiteStoreError.stepFailed(message)
        }
    }

    private func scalarString(sql: String) throws -> String? {
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, 0)
    }

    private func scalarInt(sql: String) throws -> Int {
        let stmt = try prepare(sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, SQLITE_TRANSIENT)
    }

    private func bindTextOptional(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            bindText(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindInt64Optional(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64?) {
        if let value {
            sqlite3_bind_int64(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }

    private func columnInt64Optional(_ stmt: OpaquePointer, _ index: Int32) -> Int64? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(stmt, index)
    }

    private func errorMessage() -> String {
        guard let db else { return "unknown sqlite error" }
        return String(cString: sqlite3_errmsg(db))
    }
}

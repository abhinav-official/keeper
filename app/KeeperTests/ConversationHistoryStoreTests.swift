import XCTest
import SQLite3
@testable import Keeper

final class ConversationHistoryStoreTests: XCTestCase {
    private var tempDirs: [URL] = []

    override func tearDown() {
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs.removeAll()
        super.tearDown()
    }

    func testFreshDatabaseCreatesConversationTables() throws {
        let store = try makeStore()
        XCTAssertTrue(try store.tableExists("conversations"))
        XCTAssertTrue(try store.tableExists("conversation_messages"))
        XCTAssertTrue(try store.tableExists("conversation_citations"))
        store.close()
    }

    func testV4DatabaseMigratesToV5AndPreservesData() throws {
        let paths = makePaths()
        let store = SQLiteStore(paths: paths)
        try store.open()

        // Simulate existing v4 data.
        let record = ChangeRecord(path: "/tmp/v4.txt", eventTime: Date(timeIntervalSince1970: 100), eventKind: .created, sizeBytesAfter: 1, sizeChange: nil, appName: nil)
        try store.insertBatch(events: [StoreRow.eventRow(from: record)], noiseCounts: [])
        let snapshot = SystemSnapshotRow(capturedAt: 200, ramUsedBytes: 1, ramTotalBytes: 2, cpuPercent: 3, cpuSampleSeconds: 0.2, diskAvailableBytes: 4, diskTotalBytes: 5, topAppsStatus: .ok)
        try store.insertSystemSnapshot(snapshot, topApps: [])
        XCTAssertEqual(try store.eventCount(), 1)
        XCTAssertNotNil(try store.fetchLatestSystemSnapshot())

        // Force schema_migrations to look like a v4 DB by removing v5 marker, then re-run migration path via new store.
        // (The store already ran to v5; to test migration we create a real v4 DB manually.)
        store.close()

        let v4Paths = makePaths()
        try createV4Database(at: v4Paths)
        let v4Store = SQLiteStore(paths: v4Paths)
        try v4Store.open() // should migrate to v5
        XCTAssertTrue(try v4Store.tableExists("conversations"))
        XCTAssertTrue(try v4Store.tableExists("conversation_messages"))
        XCTAssertTrue(try v4Store.tableExists("conversation_citations"))
        XCTAssertTrue(try v4Store.tableExists("events"))
        XCTAssertTrue(try v4Store.tableExists("system_snapshots"))
        XCTAssertEqual(try v4Store.eventCount(), 1)
        let events = try v4Store.fetchEvents()
        XCTAssertEqual(events.first?.path, "/tmp/v4.txt")
        v4Store.close()
    }

    func testConversationRoundTrip() throws {
        let store = try makeStore()
        let convoID = UUID().uuidString
        let created = Date(timeIntervalSince1970: 1000)
        try store.createConversation(ConversationSummary(id: convoID, title: "New conversation", createdAt: created, updatedAt: created, lastMessageAt: created))

        let user = ConversationMessageRecord(
            id: UUID().uuidString,
            conversationID: convoID,
            role: .user,
            kind: .normal,
            text: "What changed yesterday?",
            createdAt: Date(timeIntervalSince1970: 1001),
            seq: 0,
            citations: []
        )
        let citation = Citation(kind: .file, path: "/tmp/a.txt", eventDate: Date(timeIntervalSince1970: 900), eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "hello")
        let keeper = ConversationMessageRecord(
            id: UUID().uuidString,
            conversationID: convoID,
            role: .keeper,
            kind: .normal,
            text: "A file changed [cite: /tmp/a.txt | 2026-12-10 10:00]",
            createdAt: Date(timeIntervalSince1970: 1002),
            seq: 1,
            citations: [CitationRecord.from(citation: citation, messageID: UUID().uuidString, ordinal: 0)]
        )
        // Fix citation messageID
        let fixedKeeper = ConversationMessageRecord(id: keeper.id, conversationID: convoID, role: .keeper, kind: .normal, text: keeper.text, createdAt: keeper.createdAt, seq: 1, citations: [CitationRecord.from(citation: citation, messageID: keeper.id, ordinal: 0)])

        try store.appendConversationMessages(conversationID: convoID, title: "What changed yesterday?", createdAt: created, messages: [user, fixedKeeper])

        let summaries = try store.fetchConversationSummaries(limit: 10)
        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries.first?.id, convoID)
        XCTAssertEqual(summaries.first?.title, "What changed yesterday?")

        let messages = try store.fetchConversationMessages(conversationID: convoID, limit: 100)
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0].role, .user)
        XCTAssertEqual(messages[0].text, "What changed yesterday?")
        XCTAssertEqual(messages[1].role, .keeper)
        XCTAssertEqual(messages[1].citations.count, 1)
        XCTAssertEqual(messages[1].citations.first?.kind, .file)
        XCTAssertEqual(messages[1].citations.first?.path, "/tmp/a.txt")
        XCTAssertEqual(messages[1].citations.first?.eventDateText, "2026-12-10 10:00")
        store.close()
    }

    func testAppendConversationMessagesIsTransactional() throws {
        let store = try makeStore()
        let convoID = UUID().uuidString
        let created = Date(timeIntervalSince1970: 1000)
        try store.createConversation(ConversationSummary(id: convoID, title: "New conversation", createdAt: created, updatedAt: created, lastMessageAt: created))

        let user = ConversationMessageRecord(id: UUID().uuidString, conversationID: convoID, role: .user, kind: .normal, text: "q", createdAt: Date(timeIntervalSince1970: 1001), seq: 0, citations: [])
        let keeper = ConversationMessageRecord(id: UUID().uuidString, conversationID: convoID, role: .keeper, kind: .normal, text: "a", createdAt: Date(timeIntervalSince1970: 1002), seq: 1, citations: [])
        try store.appendConversationMessages(conversationID: convoID, title: "q", createdAt: created, messages: [user, keeper])

        let messages = try store.fetchConversationMessages(conversationID: convoID, limit: 100)
        XCTAssertEqual(messages.map(\.seq), [0, 1])
        XCTAssertEqual(messages.map(\.role), [.user, .keeper])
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
            .appendingPathComponent("keeper-history-tests-\(UUID().uuidString)", isDirectory: true)
        tempDirs.append(dir)
        return StorePaths(directoryURL: dir)
    }

    private func createV4Database(at paths: StorePaths) throws {
        try FileManager.default.createDirectory(at: paths.directoryURL, withIntermediateDirectories: true)
        var db: OpaquePointer?
        guard sqlite3_open_v2(paths.databaseURL.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            XCTFail("sqlite open failed"); return
        }
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, applied_at REAL NOT NULL);
        INSERT INTO schema_migrations(version, applied_at) VALUES (1, 1), (2, 2), (3, 3), (4, 4);
        CREATE TABLE events (id TEXT PRIMARY KEY, path TEXT NOT NULL, event_time REAL NOT NULL, event_kind TEXT NOT NULL, size_bytes_after INTEGER NULL, size_change INTEGER NULL, app_name TEXT NULL, recorded_at REAL NOT NULL);
        CREATE TABLE noise_counts (id INTEGER PRIMARY KEY AUTOINCREMENT, rule_id TEXT NOT NULL, rule_name TEXT NOT NULL, event_time REAL NOT NULL, count INTEGER NOT NULL, recorded_at REAL NOT NULL);
        CREATE TABLE indexed_files (path TEXT PRIMARY KEY, last_event_time REAL NULL, last_indexed_at REAL NULL, content_hash TEXT NULL, file_size INTEGER NULL, chunk_count INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL, skip_reason TEXT NULL, error_message TEXT NULL);
        CREATE TABLE chunks (id INTEGER PRIMARY KEY AUTOINCREMENT, path TEXT NOT NULL, chunk_index INTEGER NOT NULL, start_offset INTEGER NOT NULL, end_offset INTEGER NOT NULL, text TEXT NOT NULL, text_hash TEXT NOT NULL, event_time REAL NULL, indexed_at REAL NOT NULL, UNIQUE(path, chunk_index));
        CREATE TABLE git_repos (repo_path TEXT PRIMARY KEY, head_branch TEXT NULL, last_head_hash TEXT NULL, last_scanned_at REAL NULL, last_status TEXT NOT NULL, last_error TEXT NULL);
        CREATE TABLE git_commits (repo_path TEXT NOT NULL, commit_hash TEXT NOT NULL, short_hash TEXT NOT NULL, author_name TEXT NOT NULL, author_date REAL NOT NULL, message_subject TEXT NOT NULL, head_branch TEXT NULL, files_changed INTEGER NOT NULL DEFAULT 0, additions INTEGER NULL, deletions INTEGER NULL, recorded_at REAL NOT NULL, PRIMARY KEY(repo_path, commit_hash));
        CREATE TABLE git_commit_files (repo_path TEXT NOT NULL, commit_hash TEXT NOT NULL, file_path TEXT NOT NULL, additions INTEGER NULL, deletions INTEGER NULL, change_status TEXT NULL, PRIMARY KEY(repo_path, commit_hash, file_path));
        CREATE TABLE system_snapshots (id INTEGER PRIMARY KEY AUTOINCREMENT, captured_at REAL NOT NULL, ram_used_bytes INTEGER NOT NULL, ram_total_bytes INTEGER NOT NULL, cpu_percent REAL NOT NULL, cpu_sample_seconds REAL NOT NULL, disk_available_bytes INTEGER NOT NULL, disk_total_bytes INTEGER NOT NULL, top_apps_status TEXT NOT NULL DEFAULT 'ok');
        CREATE TABLE system_snapshot_top_apps (snapshot_id INTEGER NOT NULL, rank INTEGER NOT NULL, app_name TEXT NOT NULL, measure TEXT NOT NULL, measure_value_bytes INTEGER NOT NULL, PRIMARY KEY(snapshot_id, rank));
        INSERT INTO events (id, path, event_time, event_kind, size_bytes_after, size_change, app_name, recorded_at) VALUES ('e1', '/tmp/v4.txt', 100, 'created', 1, NULL, NULL, 100);
        """
        var err: UnsafeMutablePointer<Int8>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            if let err { sqlite3_free(err) }
            XCTFail("v4 db setup failed: \(msg)")
            return
        }
    }
}

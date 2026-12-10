import Foundation

enum StoreSchema {
    // S5: v2 adds index tables (indexed_files, chunks, chunks_fts, chunks_vec).
    static let currentVersion: Int = 2

    static let migrations: [Int: String] = [
        1: """
        CREATE TABLE IF NOT EXISTS schema_migrations (
            version INTEGER PRIMARY KEY,
            applied_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS events (
            id TEXT PRIMARY KEY,
            path TEXT NOT NULL,
            event_time REAL NOT NULL,
            event_kind TEXT NOT NULL,
            size_bytes_after INTEGER NULL,
            size_change INTEGER NULL,
            app_name TEXT NULL,
            recorded_at REAL NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_events_event_time ON events(event_time);
        CREATE INDEX IF NOT EXISTS idx_events_path ON events(path);

        CREATE TABLE IF NOT EXISTS noise_counts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            rule_id TEXT NOT NULL,
            rule_name TEXT NOT NULL,
            event_time REAL NOT NULL,
            count INTEGER NOT NULL,
            recorded_at REAL NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_noise_counts_event_time ON noise_counts(event_time);
        CREATE INDEX IF NOT EXISTS idx_noise_counts_rule_id ON noise_counts(rule_id);
        """,
        2: """
        CREATE TABLE IF NOT EXISTS indexed_files (
            path TEXT PRIMARY KEY,
            last_event_time REAL NULL,
            last_indexed_at REAL NULL,
            content_hash TEXT NULL,
            file_size INTEGER NULL,
            chunk_count INTEGER NOT NULL DEFAULT 0,
            status TEXT NOT NULL,
            skip_reason TEXT NULL,
            error_message TEXT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_indexed_files_status ON indexed_files(status);
        CREATE INDEX IF NOT EXISTS idx_indexed_files_last_indexed_at ON indexed_files(last_indexed_at);

        CREATE TABLE IF NOT EXISTS chunks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            path TEXT NOT NULL,
            chunk_index INTEGER NOT NULL,
            start_offset INTEGER NOT NULL,
            end_offset INTEGER NOT NULL,
            text TEXT NOT NULL,
            text_hash TEXT NOT NULL,
            event_time REAL NULL,
            indexed_at REAL NOT NULL,
            UNIQUE(path, chunk_index)
        );

        CREATE INDEX IF NOT EXISTS idx_chunks_path ON chunks(path);
        CREATE INDEX IF NOT EXISTS idx_chunks_event_time ON chunks(event_time);

        CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
            path UNINDEXED,
            chunk_index UNINDEXED,
            text,
            content='chunks',
            content_rowid='id'
        );
        """
    ]

    // sqlite-vec vec0 table is created separately after extension registration
    // because it requires the sqlite-vec extension to be loaded.
    static let vec0MigrationSQL = """
    CREATE VIRTUAL TABLE IF NOT EXISTS chunks_vec USING vec0(
        chunk_rowid INTEGER PRIMARY KEY,
        embedding float[384]
    );
    """
}

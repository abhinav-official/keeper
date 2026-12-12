import Foundation

enum StoreSchema {
    // S5: v2 adds index tables (indexed_files, chunks, chunks_fts, chunks_vec).
    // S8: v3 adds git metadata tables (no diff text).
    // S10b: v4 adds local system snapshot tables (RAM/CPU/disk/top apps). No file contents, no command lines.
    // S12: v5 adds conversation history tables (threads/messages/citations). No prompts, no secrets, no file contents.
    static let currentVersion: Int = 5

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
        """,
        3: """
        CREATE TABLE IF NOT EXISTS git_repos (
            repo_path TEXT PRIMARY KEY,
            head_branch TEXT NULL,
            last_head_hash TEXT NULL,
            last_scanned_at REAL NULL,
            last_status TEXT NOT NULL,
            last_error TEXT NULL
        );

        CREATE TABLE IF NOT EXISTS git_commits (
            repo_path TEXT NOT NULL,
            commit_hash TEXT NOT NULL,
            short_hash TEXT NOT NULL,
            author_name TEXT NOT NULL,
            author_date REAL NOT NULL,
            message_subject TEXT NOT NULL,
            head_branch TEXT NULL,
            files_changed INTEGER NOT NULL DEFAULT 0,
            additions INTEGER NULL,
            deletions INTEGER NULL,
            recorded_at REAL NOT NULL,
            PRIMARY KEY(repo_path, commit_hash)
        );

        CREATE INDEX IF NOT EXISTS idx_git_commits_repo_date ON git_commits(repo_path, author_date DESC);
        CREATE INDEX IF NOT EXISTS idx_git_commits_date ON git_commits(author_date DESC);

        CREATE TABLE IF NOT EXISTS git_commit_files (
            repo_path TEXT NOT NULL,
            commit_hash TEXT NOT NULL,
            file_path TEXT NOT NULL,
            additions INTEGER NULL,
            deletions INTEGER NULL,
            change_status TEXT NULL,
            PRIMARY KEY(repo_path, commit_hash, file_path)
        );

        CREATE INDEX IF NOT EXISTS idx_git_commit_files_repo_hash ON git_commit_files(repo_path, commit_hash);

        CREATE VIRTUAL TABLE IF NOT EXISTS git_commits_fts USING fts5(
            repo_path UNINDEXED,
            commit_hash UNINDEXED,
            short_hash UNINDEXED,
            author_name,
            message_subject,
            files_text
        );
        """,
        4: """
        CREATE TABLE IF NOT EXISTS system_snapshots (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            captured_at REAL NOT NULL,
            ram_used_bytes INTEGER NOT NULL,
            ram_total_bytes INTEGER NOT NULL,
            cpu_percent REAL NOT NULL,
            cpu_sample_seconds REAL NOT NULL,
            disk_available_bytes INTEGER NOT NULL,
            disk_total_bytes INTEGER NOT NULL,
            top_apps_status TEXT NOT NULL DEFAULT 'ok'
        );

        CREATE INDEX IF NOT EXISTS idx_system_snapshots_captured_at
            ON system_snapshots(captured_at);

        CREATE TABLE IF NOT EXISTS system_snapshot_top_apps (
            snapshot_id INTEGER NOT NULL,
            rank INTEGER NOT NULL,
            app_name TEXT NOT NULL,
            measure TEXT NOT NULL,
            measure_value_bytes INTEGER NOT NULL,
            PRIMARY KEY(snapshot_id, rank),
            FOREIGN KEY(snapshot_id) REFERENCES system_snapshots(id) ON DELETE CASCADE
        );

        CREATE INDEX IF NOT EXISTS idx_system_snapshot_top_apps_snapshot_id
            ON system_snapshot_top_apps(snapshot_id);
        """,
        5: """
        CREATE TABLE IF NOT EXISTS conversations (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            last_message_at REAL NOT NULL,
            is_deleted INTEGER NOT NULL DEFAULT 0
        );

        CREATE INDEX IF NOT EXISTS idx_conversations_last_message_at
            ON conversations(is_deleted, last_message_at DESC, updated_at DESC);

        CREATE TABLE IF NOT EXISTS conversation_messages (
            id TEXT PRIMARY KEY,
            conversation_id TEXT NOT NULL,
            role TEXT NOT NULL,
            kind TEXT NOT NULL,
            text TEXT NOT NULL,
            created_at REAL NOT NULL,
            seq INTEGER NOT NULL,
            FOREIGN KEY(conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
        );

        CREATE INDEX IF NOT EXISTS idx_conversation_messages_conversation_seq
            ON conversation_messages(conversation_id, seq);

        CREATE TABLE IF NOT EXISTS conversation_citations (
            id TEXT PRIMARY KEY,
            message_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            path TEXT NULL,
            display_title TEXT NOT NULL,
            event_date_text TEXT NOT NULL,
            snippet TEXT NOT NULL,
            source_ref TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            FOREIGN KEY(message_id) REFERENCES conversation_messages(id) ON DELETE CASCADE
        );

        CREATE INDEX IF NOT EXISTS idx_conversation_citations_message_ordinal
            ON conversation_citations(message_id, ordinal);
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

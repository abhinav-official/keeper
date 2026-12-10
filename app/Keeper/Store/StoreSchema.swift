import Foundation

enum StoreSchema {
    static let currentVersion: Int = 1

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
        """
    ]
}

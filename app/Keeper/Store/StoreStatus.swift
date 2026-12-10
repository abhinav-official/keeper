import Foundation

struct StoreStatus: Equatable, Sendable {
    let databasePath: String
    let backupPath: String
    let isOpen: Bool
    let isWALMode: Bool
    let pendingEventCount: Int
    let pendingNoiseCount: Int
    let eventsWritten: Int
    let noiseCountsWritten: Int
    let lastFlushAt: Date?
    let lastCheckpointAt: Date?
    let lastBackupAt: Date?
    let lastError: String?
}

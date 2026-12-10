import Foundation

enum IndexSkipReason: String, Codable, Equatable, Sendable {
    case notAllowedByPolicy
    case noisePath
    case internalKeeperPath
    case unsupportedFileType
    case tooLarge
    case binaryOrUnreadable
    case missing
    case emptyText
    case modelUnavailable
    case sqliteVecUnavailable
}

enum IndexFileStatus: String, Codable, Equatable, Sendable {
    case indexed
    case skipped
    case missing
    case failed
}

struct IndexJob: Equatable, Sendable {
    let path: String
    let eventTime: Date?
    let reason: String
}

struct IndexedChunk: Equatable, Sendable {
    let path: String
    let chunkIndex: Int
    let startOffset: Int
    let endOffset: Int
    let text: String
    let textHash: String
    let eventTime: Double?
    let indexedAt: Double
}

struct IndexedFileRow: Equatable, Sendable {
    let path: String
    let lastEventTime: Double?
    let lastIndexedAt: Double?
    let contentHash: String?
    let fileSize: Int64?
    let chunkCount: Int
    let status: IndexFileStatus
    let skipReason: IndexSkipReason?
    let errorMessage: String?
}

struct SearchHit: Equatable, Sendable {
    let path: String
    let chunkIndex: Int
    let text: String
    let eventTime: Double?
    let score: Double
    let source: String // "fts", "vector", "hybrid"
}

struct IndexStatusSnapshot: Equatable, Sendable {
    let isRunning: Bool
    let modelLoaded: Bool
    let sqliteVecAvailable: Bool
    let queuedPathCount: Int
    let indexedFileCount: Int
    let chunkCount: Int
    let skippedCount: Int
    let failedCount: Int
    let lastError: String?
    let lastIndexedAt: Date?
}

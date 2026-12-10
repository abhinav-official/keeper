import Foundation
import CryptoKit

final class Indexer: @unchecked Sendable {
    private let indexStore: IndexStore
    private let embedder: EmbeddingProvider
    private let reader: TextFileReader
    private let chunker: Chunker
    private let noiseMatcher: NoiseRuleMatcher
    private let storePaths: StorePaths
    private let watchPolicyProvider: () -> WatchPolicy
    private let maxChunksPerFile: Int

    init(indexStore: IndexStore, embedder: EmbeddingProvider, reader: TextFileReader = TextFileReader(), chunker: Chunker = Chunker(), noiseMatcher: NoiseRuleMatcher, storePaths: StorePaths = .default(), maxChunksPerFile: Int = 200, watchPolicyProvider: @escaping () -> WatchPolicy) {
        self.indexStore = indexStore
        self.embedder = embedder
        self.reader = reader
        self.chunker = chunker
        self.noiseMatcher = noiseMatcher
        self.storePaths = storePaths
        self.maxChunksPerFile = max(1, maxChunksPerFile)
        self.watchPolicyProvider = watchPolicyProvider
    }

    @discardableResult
    func index(path rawPath: String, eventTime: Date?) -> IndexFileStatus {
        let path = PermissionPreferences.normalize(path: rawPath)
        let eventTimeSec = eventTime?.timeIntervalSince1970
        let policy = IndexableFilePolicy(watchPolicy: watchPolicyProvider(), noiseMatcher: noiseMatcher, storePaths: storePaths, maxBytes: reader.maxBytes)

        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value
        let exists = FileManager.default.fileExists(atPath: path)

        if !exists {
            try? indexStore.markMissing(path: path, eventTime: eventTimeSec)
            return .missing
        }

        if let reason = policy.evaluate(path: path, fileSize: size) {
            // If policy blocks, keep no new index work. For blocked existing indexed files, remove from search by deleting?
            // D-008: paused/excluded writes no records; plan says keep existing rows but filter search results by policy.
            // So do not delete; just don't index. Mark skipped for visibility.
            if reason == .missing {
                try? indexStore.markMissing(path: path, eventTime: eventTimeSec)
                return .missing
            }
            try? indexStore.markSkipped(path: path, reason: reason, eventTime: eventTimeSec, fileSize: size)
            return .skipped
        }

        guard indexStore.hasVec0() else {
            try? indexStore.markFailed(path: path, reason: "sqlite-vec unavailable", eventTime: eventTimeSec)
            return .failed
        }

        let text: String
        do {
            text = try reader.read(path: path)
        } catch let e as TextReadError {
            switch e {
            case .missing:
                try? indexStore.markMissing(path: path, eventTime: eventTimeSec)
                return .missing
            case .tooLarge(let s):
                try? indexStore.markSkipped(path: path, reason: .tooLarge, eventTime: eventTimeSec, fileSize: s)
                return .skipped
            case .binaryOrUnreadable:
                try? indexStore.markSkipped(path: path, reason: .binaryOrUnreadable, eventTime: eventTimeSec, fileSize: size)
                return .skipped
            }
        } catch {
            try? indexStore.markFailed(path: path, reason: String(describing: error), eventTime: eventTimeSec)
            return .failed
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try? indexStore.markSkipped(path: path, reason: .emptyText, eventTime: eventTimeSec, fileSize: size)
            return .skipped
        }

        let hash = Self.sha256(text)
        if let existing = try? indexStore.indexedFile(path: path), existing.contentHash == hash, existing.status == .indexed {
            // unchanged content hash => skip re-embed (plan requirement)
            try? indexStore.upsertIndexedFile(IndexedFileRow(path: path, lastEventTime: eventTimeSec ?? existing.lastEventTime, lastIndexedAt: existing.lastIndexedAt, contentHash: hash, fileSize: size, chunkCount: existing.chunkCount, status: .indexed, skipReason: nil, errorMessage: nil))
            return .indexed
        }

        let chunks = Array(chunker.chunk(text: text).prefix(maxChunksPerFile))
        if chunks.isEmpty {
            try? indexStore.markSkipped(path: path, reason: .emptyText, eventTime: eventTimeSec, fileSize: size)
            return .skipped
        }

        do {
            try embedder.loadIfNeeded()
        } catch {
            try? indexStore.markFailed(path: path, reason: "model unavailable: \(error)", eventTime: eventTimeSec)
            return .failed
        }

        let embeddings: [[Float]]
        do {
            embeddings = try embedInBatches(chunks.map(\.text), batchSize: 8)
        } catch {
            try? indexStore.markFailed(path: path, reason: "embedding failed: \(error)", eventTime: eventTimeSec)
            return .failed
        }
        guard embeddings.count == chunks.count else {
            try? indexStore.markFailed(path: path, reason: "embedding count mismatch", eventTime: eventTimeSec)
            return .failed
        }

        let now = Date().timeIntervalSince1970
        let rows = chunks.enumerated().map { i, c in
            IndexedChunk(path: path, chunkIndex: c.index, startOffset: c.startOffset, endOffset: c.endOffset, text: c.text, textHash: Self.sha256(c.text), eventTime: eventTimeSec, indexedAt: now)
        }

        do {
            try indexStore.replaceChunks(forPath: path, chunks: rows, embeddings: embeddings, eventTime: eventTimeSec, contentHash: hash, fileSize: size)
            return .indexed
        } catch {
            try? indexStore.markFailed(path: path, reason: "store failed: \(error)", eventTime: eventTimeSec)
            return .failed
        }
    }

    func remove(path rawPath: String, eventTime: Date?) -> IndexFileStatus {
        let path = PermissionPreferences.normalize(path: rawPath)
        do {
            try indexStore.markMissing(path: path, eventTime: eventTime?.timeIntervalSince1970)
            return .missing
        } catch {
            return .failed
        }
    }

    private func embedInBatches(_ texts: [String], batchSize: Int) throws -> [[Float]] {
        var out: [[Float]] = []
        out.reserveCapacity(texts.count)
        var i = 0
        while i < texts.count {
            let end = min(texts.count, i + max(1, batchSize))
            let batch = Array(texts[i..<end])
            let vectors = try embedder.embed(texts: batch)
            out.append(contentsOf: vectors)
            i = end
        }
        return out
    }

    static func sha256(_ text: String) -> String {
        let data = Data(text.utf8)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

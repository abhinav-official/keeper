import Foundation

protocol ChunkRetrieving: Sendable {
    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk]
}

final class HybridChunkRetriever: ChunkRetrieving, @unchecked Sendable {
    private let indexStore: IndexStore
    private let embedder: EmbeddingProvider
    private let gitStore: GitStore?
    private let snapshotStore: (any SystemSnapshotStoring)?
    private let limit: Int

    init(indexStore: IndexStore, embedder: EmbeddingProvider, gitStore: GitStore? = nil, snapshotStore: (any SystemSnapshotStoring)? = nil, limit: Int = ChatLimits.maxRetrievedChunks) {
        self.indexStore = indexStore
        self.embedder = embedder
        self.gitStore = gitStore
        self.snapshotStore = snapshotStore
        self.limit = max(1, limit)
    }

    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk] {
        let wantsSnapshot = Self.isSystemSnapshotIntent(question)
        var results: [RetrievedChunk] = []
        var fileSearchError: ChatFailure?

        if indexStore.hasVec0() {
            do {
                try embedder.loadIfNeeded()
                let vectors = try embedder.embed(texts: [question])
                guard let queryEmbedding = vectors.first, !queryEmbedding.isEmpty else {
                    throw ChatFailure.searchUnavailable("empty query embedding")
                }
                let hits = try indexStore.search(query: question, queryEmbedding: queryEmbedding, limit: limit, policy: policy)
                results = hits.map { hit in
                    RetrievedChunk(
                        kind: .file,
                        path: hit.path,
                        chunkIndex: hit.chunkIndex,
                        text: hit.text,
                        eventTime: hit.eventTime.map { Date(timeIntervalSince1970: $0) },
                        score: hit.score,
                        source: hit.source
                    )
                }
            } catch let e as ChatFailure {
                if wantsSnapshot { fileSearchError = e } else { throw e }
            } catch {
                let e = ChatFailure.storeUnavailable(String(describing: error))
                if wantsSnapshot { fileSearchError = e } else { throw e }
            }
        } else {
            if !wantsSnapshot {
                throw ChatFailure.indexUnavailable
            }
            // Snapshot-intent question: skip unavailable file index and continue to snapshot evidence.
        }

        // S8: merge git commit evidence (FTS keyword only, no embeddings, no diff text).
        if let gitStore {
            do {
                let gitHits = try gitStore.searchCommits(query: question, limit: limit, policy: policy)
                let gitChunks = gitHits.map { hit in
                    RetrievedChunk(
                        kind: .gitCommit,
                        path: hit.repoPath,
                        chunkIndex: 0,
                        text: "Branch: \(hit.headBranch ?? "unknown")",
                        eventTime: hit.authorDate,
                        score: hit.score,
                        source: hit.source,
                        commitHash: hit.commitHash,
                        shortHash: hit.shortHash,
                        repoPath: hit.repoPath,
                        messageSubject: hit.messageSubject,
                        filesSummary: hit.filesSummary
                    )
                }
                results.append(contentsOf: gitChunks)
            } catch {
                // Git evidence is additive; file search still works.
                NSLog("Keeper: git search failed (non-fatal)")
            }
        }

        // S10b: system snapshot evidence (numeric rows, no embeddings). Additive and non-fatal.
        var snapshotRetrievalFailed = false
        if wantsSnapshot, let snapshotStore {
            do {
                let snapshotChunks = try Self.retrieveSnapshotChunks(question: question, store: snapshotStore, limit: min(3, limit))
                results.append(contentsOf: snapshotChunks)
            } catch {
                snapshotRetrievalFailed = true
                NSLog("Keeper: system snapshot retrieval failed (non-fatal when other evidence exists): \(error)")
            }
        }

        // Keep best overall, but don't drop all file evidence when scores are close.
        results.sort { lhs, rhs in
            if lhs.score == rhs.score { return (lhs.eventTime ?? .distantPast) > (rhs.eventTime ?? .distantPast) }
            return lhs.score > rhs.score
        }
        if results.count > limit {
            results = Array(results.prefix(limit))
        }

        if results.isEmpty, wantsSnapshot, snapshotRetrievalFailed {
            throw ChatFailure.storeUnavailable("system snapshot retrieval failed")
        }
        if results.isEmpty, let fileSearchError {
            throw fileSearchError
        }
        return results
    }

    static func isSystemSnapshotIntent(_ question: String) -> Bool {
        let q = question.lowercased()
        let keywords = [
            "cpu", "memory", "ram", "disk", "top apps", "top app",
            "snapshot", "system", "how busy", "what was running",
            "storage", "space left", "free space"
        ]
        return keywords.contains(where: { q.contains($0) })
    }

    static func retrieveSnapshotChunks(question: String, store: any SystemSnapshotStoring, limit: Int, now: Date = Date()) throws -> [RetrievedChunk] {
        let latest = try store.fetchLatestSystemSnapshot()
        guard let latest else { return [] }

        var selected: [SystemSnapshotRecord] = [latest]

        // If the question contains an explicit date (yyyy-mm-dd) try to fetch nearest snapshots around it.
        if let day = extractDate(from: question) {
            let cal = Calendar(identifier: .gregorian)
            let start = cal.startOfDay(for: day).timeIntervalSince1970
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))?.timeIntervalSince1970 ?? (start + 86400)
            let dayRows = try store.fetchSystemSnapshots(from: start, to: end, limit: 3)
            for row in dayRows where !selected.contains(where: { $0.id == row.id }) {
                selected.append(row)
            }
        }

        // Add previous snapshot for simple context/delta when available.
        if selected.count < limit {
            let recent = try store.fetchSystemSnapshots(from: nil, to: latest.capturedAt - 1, limit: 1)
            for row in recent where !selected.contains(where: { $0.id == row.id }) {
                selected.append(row)
            }
        }

        // Keep newest-first, bounded.
        selected.sort { lhs, rhs in
            if lhs.capturedAt == rhs.capturedAt { return lhs.id > rhs.id }
            return lhs.capturedAt > rhs.capturedAt
        }
        if selected.count > limit {
            selected = Array(selected.prefix(limit))
        }

        return selected.map { record in
            RetrievedChunk(
                kind: .systemSnapshot,
                path: "System snapshot",
                chunkIndex: 0,
                text: snapshotSummaryText(record),
                eventTime: record.capturedDate,
                score: (record.id == latest.id) ? 1.0 : 0.8,
                source: "snapshot"
            )
        }
    }

    static func snapshotSummaryText(_ record: SystemSnapshotRecord) -> String {
        let ramUsed = ByteCountFormatter.string(fromByteCount: record.ramUsedBytes, countStyle: .memory)
        let ramTotal = ByteCountFormatter.string(fromByteCount: record.ramTotalBytes, countStyle: .memory)
        let diskFree = ByteCountFormatter.string(fromByteCount: record.diskAvailableBytes, countStyle: .memory)
        let diskTotal = ByteCountFormatter.string(fromByteCount: record.diskTotalBytes, countStyle: .memory)
        let cpu = String(format: "%.1f%%", record.cpuPercent)
        let interval = String(format: "%.0f seconds", record.cpuSampleSeconds)
        var parts: [String] = []
        parts.append("CPU \(cpu) over \(interval).")
        parts.append("Memory used \(ramUsed) of \(ramTotal).")
        parts.append("Disk free \(diskFree) of \(diskTotal).")
        if record.topAppsStatus == .unavailable || record.topApps.isEmpty {
            parts.append("Top apps by memory: unavailable for this snapshot.")
        } else {
            let names = record.topApps.prefix(5).map { "\($0.appName) (\(ByteCountFormatter.string(fromByteCount: $0.measureValueBytes, countStyle: .memory)))" }
            let label = record.topAppsStatus == .partial ? "Top apps by memory (partial)" : "Top apps by memory"
            parts.append("\(label): \(names.joined(separator: ", ")).")
        }
        return parts.joined(separator: " ")
    }

    private static func extractDate(from text: String) -> Date? {
        let pattern = #"(20\d{2})-(\d{2})-(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges == 4 else { return nil }
        let y = Int(ns.substring(with: m.range(at: 1))) ?? 0
        let mo = Int(ns.substring(with: m.range(at: 2))) ?? 0
        let d = Int(ns.substring(with: m.range(at: 3))) ?? 0
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone.current
        comps.year = y; comps.month = mo; comps.day = d
        return comps.date
    }
}
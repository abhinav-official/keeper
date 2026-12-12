import Foundation

protocol ChunkRetrieving: Sendable {
    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk]
}

final class HybridChunkRetriever: ChunkRetrieving, @unchecked Sendable {
    private let indexStore: IndexStore
    private let embedder: EmbeddingProvider
    private let gitStore: GitStore?
    private let limit: Int

    init(indexStore: IndexStore, embedder: EmbeddingProvider, gitStore: GitStore? = nil, limit: Int = ChatLimits.maxRetrievedChunks) {
        self.indexStore = indexStore
        self.embedder = embedder
        self.gitStore = gitStore
        self.limit = max(1, limit)
    }

    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk] {
        guard indexStore.hasVec0() else {
            throw ChatFailure.indexUnavailable
        }
        do {
            try embedder.loadIfNeeded()
        } catch {
            throw ChatFailure.searchUnavailable("embedding model unavailable")
        }

        let vectors: [[Float]]
        do {
            vectors = try embedder.embed(texts: [question])
        } catch {
            throw ChatFailure.searchUnavailable("embedding failed")
        }
        guard let queryEmbedding = vectors.first, !queryEmbedding.isEmpty else {
            throw ChatFailure.searchUnavailable("empty query embedding")
        }

        let hits: [SearchHit]
        do {
            hits = try indexStore.search(query: question, queryEmbedding: queryEmbedding, limit: limit, policy: policy)
        } catch {
            throw ChatFailure.storeUnavailable(String(describing: error))
        }

        var results = hits.map { hit in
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

        // Keep best overall, but don't drop all file evidence when scores are close.
        results.sort { lhs, rhs in
            if lhs.score == rhs.score { return (lhs.eventTime ?? .distantPast) > (rhs.eventTime ?? .distantPast) }
            return lhs.score > rhs.score
        }
        if results.count > limit {
            results = Array(results.prefix(limit))
        }
        return results
    }
}

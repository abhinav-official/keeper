import Foundation

protocol ChunkRetrieving: Sendable {
    func retrieve(question: String, policy: WatchPolicy) throws -> [RetrievedChunk]
}

final class HybridChunkRetriever: ChunkRetrieving, @unchecked Sendable {
    private let indexStore: IndexStore
    private let embedder: EmbeddingProvider
    private let limit: Int

    init(indexStore: IndexStore, embedder: EmbeddingProvider, limit: Int = ChatLimits.maxRetrievedChunks) {
        self.indexStore = indexStore
        self.embedder = embedder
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

        return hits.map { hit in
            RetrievedChunk(
                path: hit.path,
                chunkIndex: hit.chunkIndex,
                text: hit.text,
                eventTime: hit.eventTime.map { Date(timeIntervalSince1970: $0) },
                score: hit.score,
                source: hit.source
            )
        }
    }
}

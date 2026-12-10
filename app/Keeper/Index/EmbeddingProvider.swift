import Foundation

protocol EmbeddingProvider: Sendable {
    var modelName: String { get }
    var dimension: Int { get }
    func loadIfNeeded() throws
    func embed(texts: [String]) throws -> [[Float]]
}

enum EmbeddingProviderError: Error, LocalizedError, Equatable {
    case modelUnavailable(String)
    case dimensionMismatch(expected: Int, got: Int)
    case inferenceFailed(String)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let msg): return "Embedding model unavailable: \(msg)"
        case .dimensionMismatch(let expected, let got): return "Embedding dimension mismatch: expected \(expected), got \(got)"
        case .inferenceFailed(let msg): return "Embedding inference failed: \(msg)"
        }
    }
}

/// Deterministic test/dev embedder (NOT MiniLM). Used only in tests.
final class DeterministicEmbedder: EmbeddingProvider, @unchecked Sendable {
    let modelName = "deterministic-test-384"
    let dimension: Int
    private var loaded = false
    private let lock = NSLock()

    init(dimension: Int = 384) { self.dimension = dimension }

    func loadIfNeeded() throws {
        lock.lock(); loaded = true; lock.unlock()
    }

    func embed(texts: [String]) throws -> [[Float]] {
        try loadIfNeeded()
        return texts.map { text in
            var v = [Float](repeating: 0, count: dimension)
            let bytes = Array(text.utf8)
            if bytes.isEmpty { v[0] = 1; return v }
            for (i, b) in bytes.enumerated() {
                v[i % dimension] += Float(b) / 255.0
                v[(i * 7 + 13) % dimension] += Float((i % 31) + 1) / 31.0
            }
            // simple token-ish features
            for token in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                let h = abs(token.hashValue)
                v[h % dimension] += 1.0
                v[(h / 97) % dimension] += 0.5
            }
            let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
            if norm > 0 { for i in v.indices { v[i] /= norm } }
            return v
        }
    }
}

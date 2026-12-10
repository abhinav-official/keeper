import XCTest
@testable import Keeper

final class MiniLMEmbedderTests: XCTestCase {
    func testWordPieceTokenizationRespectsMaxTokens() throws {
        let vocabURL = Self.repoVocabURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: vocabURL.path), "vocab.txt must be present")
        let vocab = try MiniLMEmbedder.loadVocab(url: vocabURL)
        let text = Array(repeating: "keeper indexing mac files", count: 200).joined(separator: " ")
        let ids = MiniLMEmbedder.tokenize(text: text, vocab: vocab, unkID: vocab["[UNK]"] ?? 100, clsID: vocab["[CLS]"] ?? 101, sepID: vocab["[SEP]"] ?? 102, maxTokens: 256)
        XCTAssertLessThanOrEqual(ids.count, 256)
        XCTAssertEqual(ids.first, vocab["[CLS]"] ?? 101)
        XCTAssertEqual(ids.last, vocab["[SEP]"] ?? 102)
    }

    func testMissingModelFileFailsExplicitly() {
        let missingModel = URL(fileURLWithPath: "/tmp/keeper-missing-model-\(UUID().uuidString).onnx")
        let vocabURL = Self.repoVocabURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: vocabURL.path), "vocab.txt must be present for this test")
        let embedder = MiniLMEmbedder(modelURL: missingModel, vocabURL: vocabURL)
        XCTAssertFalse(embedder.hasBundledAssets)

        XCTAssertThrowsError(try embedder.embed(texts: ["hello"])) { error in
            guard case .modelUnavailable(let msg) = error as? EmbeddingProviderError else {
                return XCTFail("Expected modelUnavailable, got \(error)")
            }
            let lower = msg.lowercased()
            XCTAssertTrue(lower.contains("not found") || lower.contains("missing") || lower.contains("unavailable"), "Expected clear missing-model message, got: \(msg)")
        }
    }

    func testRealMiniLMEmbedsSimilarTextsCloserThanDifferent() throws {
        let embedder = MiniLMEmbedder(modelURL: Self.repoModelURL(), vocabURL: Self.repoVocabURL())
        XCTAssertTrue(embedder.hasBundledAssets)

        let texts = [
            "The cat sat on the mat.",
            "A kitten was resting on a rug.",
            "Quantum gravity unifies physics and spacetime."
        ]
        let vectors = try embedder.embed(texts: texts)
        XCTAssertEqual(vectors.count, 3)
        XCTAssertEqual(vectors[0].count, 384)
        XCTAssertEqual(vectors[1].count, 384)
        XCTAssertEqual(vectors[2].count, 384)

        // All finite
        for v in vectors {
            XCTAssertEqual(v.count, 384)
            XCTAssertTrue(v.allSatisfy { $0.isFinite }, "Embedding contains non-finite values")
        }

        let similarDistance = Self.cosineDistance(vectors[0], vectors[1])
        let differentDistanceA = Self.cosineDistance(vectors[0], vectors[2])
        let differentDistanceB = Self.cosineDistance(vectors[1], vectors[2])

        // Print for smoke/proof visibility in test logs.
        print("S5_REAL_MODEL_SMOKE dim=\(vectors[0].count) similar(cat/kitten)=\(similarDistance) different(cat/quantum)=\(differentDistanceA) different(kitten/quantum)=\(differentDistanceB)")

        XCTAssertLessThan(similarDistance, differentDistanceA, "Similar texts should be nearer than different texts")
        XCTAssertLessThan(similarDistance, differentDistanceB, "Similar texts should be nearer than different texts")
    }

    func testDeterministicEmbedderProduces384Dims() throws {
        let embedder = DeterministicEmbedder()
        let vectors = try embedder.embed(texts: ["hello", "world"])
        XCTAssertEqual(vectors.count, 2)
        XCTAssertEqual(vectors[0].count, 384)
        XCTAssertEqual(vectors[1].count, 384)
    }

    // MARK: - Helpers

    private static func repoModelURL() -> URL {
        if let bundled = Bundle.main.url(forResource: "model_quantized", withExtension: "onnx") {
            return bundled
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent() // .../app
            .appendingPathComponent("Keeper/Resources/Models/all-MiniLM-L6-v2/model_quantized.onnx")
    }

    private static func repoVocabURL() -> URL {
        if let bundled = Bundle.main.url(forResource: "vocab", withExtension: "txt") {
            return bundled
        }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent() // .../app
            .appendingPathComponent("Keeper/Resources/Models/all-MiniLM-L6-v2/vocab.txt")
    }

    private static func cosineDistance(_ a: [Float], _ b: [Float]) -> Double {
        precondition(a.count == b.count)
        var dot: Double = 0
        var na: Double = 0
        var nb: Double = 0
        for i in 0..<a.count {
            let x = Double(a[i])
            let y = Double(b[i])
            dot += x * y
            na += x * x
            nb += y * y
        }
        let denom = (sqrt(na) * sqrt(nb))
        if denom == 0 { return 1.0 }
        return 1.0 - (dot / denom)
    }
}

import XCTest
@testable import Keeper

final class MiniLMEmbedderTests: XCTestCase {
    func testWordPieceTokenizationRespectsMaxTokens() throws {
        // Prefer bundled vocab (app bundle), then fall back to repo path.
        let vocabURL = Bundle.main.url(forResource: "vocab", withExtension: "txt")
            ?? URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent() // .../app/KeeperTests
                .appendingPathComponent("Keeper/Resources/Models/all-MiniLM-L6-v2/vocab.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vocabURL.path), "vocab.txt must be present (bundled or repo path)")
        let vocab = try MiniLMEmbedder.loadVocab(url: vocabURL)
        let text = Array(repeating: "keeper indexing mac files", count: 200).joined(separator: " ")
        let ids = MiniLMEmbedder.tokenize(text: text, vocab: vocab, unkID: vocab["[UNK]"] ?? 100, clsID: vocab["[CLS]"] ?? 101, sepID: vocab["[SEP]"] ?? 102, maxTokens: 256)
        XCTAssertLessThanOrEqual(ids.count, 256)
        XCTAssertEqual(ids.first, vocab["[CLS]"] ?? 101)
        XCTAssertEqual(ids.last, vocab["[SEP]"] ?? 102)
    }

    func testEmbedderFailsClearlyWhenRuntimeUnavailable() throws {
        let modelURL = Bundle.main.url(forResource: "model_quantized", withExtension: "onnx")
            ?? URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Keeper/Resources/Models/all-MiniLM-L6-v2/model_quantized.onnx")
        let vocabURL = Bundle.main.url(forResource: "vocab", withExtension: "txt")
            ?? URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Keeper/Resources/Models/all-MiniLM-L6-v2/vocab.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: modelURL.path), "model_quantized.onnx must be present")
        XCTAssertTrue(FileManager.default.fileExists(atPath: vocabURL.path), "vocab.txt must be present")
        let embedder = MiniLMEmbedder(modelURL: modelURL, vocabURL: vocabURL)
        XCTAssertTrue(embedder.hasBundledAssets)
        // In this environment ORT is not linked; embedder must fail explicitly (no silent swap).
        XCTAssertThrowsError(try embedder.embed(texts: ["hello"])) { error in
            guard case .modelUnavailable(let msg) = error as? EmbeddingProviderError else {
                return XCTFail("Expected modelUnavailable, got \(error)")
            }
            let lower = msg.lowercased()
            XCTAssertTrue(lower.contains("onnx runtime") || lower.contains("model") || lower.contains("unavailable"))
        }
    }

    func testDeterministicEmbedderProduces384Dims() throws {
        let embedder = DeterministicEmbedder()
        let vectors = try embedder.embed(texts: ["hello", "world"])
        XCTAssertEqual(vectors.count, 2)
        XCTAssertEqual(vectors[0].count, 384)
        XCTAssertEqual(vectors[1].count, 384)
    }
}

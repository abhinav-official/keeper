import XCTest
@testable import Keeper

final class ChunkerTests: XCTestCase {
    func testEmptyTextProducesNoChunks() {
        let chunker = Chunker()
        XCTAssertTrue(chunker.chunk(text: "   \n\n  ").isEmpty)
    }

    func testSmallTextProducesSingleChunk() {
        let chunker = Chunker(maxTokens: 256, overlapTokens: 32)
        let chunks = chunker.chunk(text: "Hello Keeper index.")
        XCTAssertEqual(chunks.count, 1)
        XCTAssertEqual(chunks[0].index, 0)
        XCTAssertTrue(chunks[0].text.contains("Hello Keeper index."))
    }

    func testLargeTextIsSplitWithOverlap() {
        let words = (0..<600).map { "word\($0)" }.joined(separator: " ")
        let chunker = Chunker(maxTokens: 100, overlapTokens: 20, maxChunksPerFile: 50)
        let chunks = chunker.chunk(text: words)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertEqual(chunks.first?.index, 0)
        XCTAssertEqual(chunks.last?.index, chunks.count - 1)
        // overlap means chunk 2 should contain some words from end of chunk 1
        if chunks.count >= 2 {
            let firstWords = Set(chunks[0].text.split(separator: " ").suffix(10).map(String.init))
            let secondWords = Set(chunks[1].text.split(separator: " ").prefix(30).map(String.init))
            XCTAssertFalse(firstWords.isDisjoint(with: secondWords))
        }
    }

    func testChunkCountIsCapped() {
        let words = (0..<5000).map { "w\($0)" }.joined(separator: " ")
        let chunker = Chunker(maxTokens: 64, overlapTokens: 8, maxChunksPerFile: 5)
        let chunks = chunker.chunk(text: words)
        XCTAssertEqual(chunks.count, 5)
    }
}

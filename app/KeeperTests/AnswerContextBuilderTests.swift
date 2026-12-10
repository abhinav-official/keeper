import XCTest
@testable import Keeper

final class AnswerContextBuilderTests: XCTestCase {
    func testBuildsBoundedContextWithOnlyAllowedFields() {
        let builder = AnswerContextBuilder(maxChunks: 2, maxChunkChars: 20, maxTotalChars: 10_000)
        let chunks = [
            RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "hello world this is long", eventTime: Date(timeIntervalSince1970: 1_700_000_000), score: 1, source: "hybrid"),
            RetrievedChunk(path: "/tmp/b.md", chunkIndex: 1, text: "second", eventTime: nil, score: 0.5, source: "fts"),
            RetrievedChunk(path: "/tmp/c.md", chunkIndex: 2, text: "third should be capped", eventTime: nil, score: 0.4, source: "fts"),
        ]

        let grounded = builder.build(from: chunks)
        XCTAssertEqual(grounded.count, 2) // capped
        XCTAssertEqual(grounded[0].citation.path, "/tmp/a.md")
        XCTAssertEqual(grounded[0].citation.chunkIndex, 0)
        XCTAssertTrue(grounded[0].contextText.contains("File: /tmp/a.md"))
        XCTAssertTrue(grounded[0].contextText.contains("Date:"))
        XCTAssertTrue(grounded[0].contextText.contains("Excerpt:"))
        XCTAssertTrue(grounded[0].citation.snippet.hasSuffix("...")) // truncated
        XCTAssertEqual(grounded[1].citation.eventDateText, "date unknown")
    }

    func testTotalCharCapStopsAddingChunks() {
        let builder = AnswerContextBuilder(maxChunks: 10, maxChunkChars: 500, maxTotalChars: 80)
        let chunks = [
            RetrievedChunk(path: "/tmp/a.md", chunkIndex: 0, text: "first chunk text", eventTime: nil, score: 1, source: "fts"),
            RetrievedChunk(path: "/tmp/b.md", chunkIndex: 0, text: "second chunk text", eventTime: nil, score: 0.9, source: "fts"),
        ]
        let grounded = builder.build(from: chunks)
        XCTAssertEqual(grounded.count, 1)
    }
}

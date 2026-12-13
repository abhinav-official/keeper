import XCTest
@testable import Keeper

final class AnswerCitationValidatorTests: XCTestCase {
    private func grounded(path: String = "/tmp/a.md", date: String = "2026-12-10 10:00", chunk: Int = 0) -> GroundedChunk {
        GroundedChunk(
            citation: Citation(path: path, eventDate: nil, eventDateText: date, chunkIndex: chunk, snippet: "snippet"),
            contextText: "File: \(path)\nDate: \(date)\nExcerpt: snippet"
        )
    }

    func testAcceptsAnswerWithKnownCitation() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "You edited the file. [cite: /tmp/a.md | 2026-12-10 10:00]", groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.first?.path, "/tmp/a.md")
        XCTAssertEqual(result.displayText, "You edited the file.")
    }

    func testMissingCitationSingleChunkIsInferredSafely() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "You edited the file.", groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.first?.path, "/tmp/a.md")
        XCTAssertEqual(result.displayText, "You edited the file.")
    }

    func testMissingCitationMultipleChunksFallsBackToTopGroundedChunk() {
        // S16: prefer a real grounded citation over a false retry.
        let validator = AnswerCitationValidator()
        let chunks = [grounded(path: "/tmp/a.md"), grounded(path: "/tmp/b.md", chunk: 1)]
        let result = validator.validate(answerText: "Something changed recently.", groundedChunks: chunks)
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.map(\.path), ["/tmp/a.md"])
    }

    func testMissingCitationMultipleChunksWithFilenameMentionIsInferred() {
        let validator = AnswerCitationValidator()
        let chunks = [grounded(path: "/tmp/notes.md"), grounded(path: "/tmp/plan.md", chunk: 1)]
        let result = validator.validate(answerText: "You updated notes.md with new items.", groundedChunks: chunks)
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.map(\.path), ["/tmp/notes.md"])
    }

    func testRejectsUnknownCitationPath() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "You edited it. [cite: /tmp/other.md | 2026-12-10 10:00]", groundedChunks: [grounded()])
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.failure, .invalidCitations)
    }

    func testAcceptsCanonicalNoRecordText() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: NoRecordAnswer.text, groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertTrue(result.citations.isEmpty)
        XCTAssertEqual(result.displayText, NoRecordAnswer.text)
    }

    func testRejectsEmptyAnswer() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "   ", groundedChunks: [grounded()])
        XCTAssertFalse(result.isValid)
    }

    func testDisplayTextStripsMarkersAndKeepsReadableParagraphs() {
        let validator = AnswerCitationValidator()
        let answer = "First paragraph. [cite: /tmp/a.md | 2026-12-10 10:00]\n\nSecond sentence. [cite: /tmp/a.md | 2026-12-10 10:00]"
        let result = validator.validate(answerText: answer, groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.displayText, "First paragraph.\n\nSecond sentence.")
    }

    func testAcceptsUniqueBasenameCitation() {
        let validator = AnswerCitationValidator()
        let chunks = [grounded(path: "/Users/me/Documents/notes.md", date: "2026-12-10 10:00")]
        let result = validator.validate(answerText: "Updated notes. [cite: notes.md | 2026-12-10 10:00]", groundedChunks: chunks)
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.first?.path, "/Users/me/Documents/notes.md")
    }
}

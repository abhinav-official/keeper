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
    }

    func testRejectsMissingCitation() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "You edited the file.", groundedChunks: [grounded()])
        XCTAssertFalse(result.isValid)
        XCTAssertEqual(result.failure, .invalidCitations)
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
    }

    func testRejectsEmptyAnswer() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "   ", groundedChunks: [grounded()])
        XCTAssertFalse(result.isValid)
    }
}

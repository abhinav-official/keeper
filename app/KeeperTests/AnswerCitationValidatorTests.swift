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

    func testCurlyApostropheNoRecordWithCitationNormalizes() {
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "Mars date isn\u{2019}t listed. I couldn\u{2019}t find a record for that on this Mac [cite: /tmp/a.md | 2026-12-10 10:00].", groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertTrue(result.citations.isEmpty)
        XCTAssertEqual(result.displayText, NoRecordAnswer.text)
        let exact = validator.validate(answerText: "I couldn\u{2019}t find a record for that on this Mac.", groundedChunks: [grounded()])
        XCTAssertTrue(exact.isValid)
        XCTAssertTrue(exact.citations.isEmpty)
        XCTAssertEqual(exact.displayText, NoRecordAnswer.text)
    }

    func testMalformedCommitTagStrippedFromDisplay() {
        let chunks = [GroundedChunk(citation: Citation(kind: .gitCommit, path: "/tmp/repo", eventDate: nil, eventDateText: "2026-12-18", chunkIndex: 0, snippet: "backup", commitHash: "9f31c2a", shortHash: "9f31c2a", repoPath: "/tmp/repo", messageSubject: "backup"), contextText: "Commit: 9f31c2a")]
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "Backup rotation changed [commit 9f31c2a | 2026-12-18].", groundedChunks: chunks)
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.displayText, "Backup rotation changed.")
        let variant = validator.validate(answerText: "Backup rotation changed [cite: commit: 9f31c2a | 2026-12-18].", groundedChunks: chunks)
        XCTAssertTrue(variant.isValid)
        XCTAssertEqual(variant.citations.first?.shortHash, "9f31c2a")
    }

    func testRefusalPhrasingNormalizesToNoRecord() {
        let validator = AnswerCitationValidator()
        for text in ["No mention of olive oil brand is found in the records.",
                     "The salary was not stated in the note [cite: /tmp/a.md | 2026-12-01]."] {
            let result = validator.validate(answerText: text, groundedChunks: [grounded()])
            XCTAssertEqual(result.displayText, NoRecordAnswer.text)
            XCTAssertTrue(result.citations.isEmpty)
        }
    }

    func testInvalidMarkerDroppedWhenValidMarkerPresent() {
        let result = AnswerCitationValidator().validate(
            answerText: "Panel spacing polished [cite: commit 111bbbb | 2026-12-22], touched no files [cite: /Users/a/keeper | 2026-12-22].",
            groundedChunks: [GroundedChunk(citation: Citation(kind: .gitCommit, path: "/Users/a/keeper", eventDate: nil, eventDateText: "2026-12-22", chunkIndex: 0, snippet: "panel", commitHash: "111bbbb", shortHash: "111bbbb", repoPath: "/Users/a/keeper", messageSubject: "panel"), contextText: "Commit")])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertFalse(result.displayText.contains("[cite:"))
    }

    func testPlaceholderMarkerFallsBackToInferredCitation() {
        let result = AnswerCitationValidator().validate(
            answerText: "The gym fee is 1800 monthly [cite: Record 1 | <date>].",
            groundedChunks: [grounded()])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
    }
}

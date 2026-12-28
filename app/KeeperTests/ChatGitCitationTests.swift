import XCTest
@testable import Keeper

final class ChatGitCitationTests: XCTestCase {
    func testValidatorAcceptsGitCommitCitation() {
        let citation = Citation(kind: .gitCommit, path: "/repo", eventDate: Date(timeIntervalSince1970: 0), eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "msg", commitHash: "abc123def", shortHash: "abc123d", repoPath: "/repo", messageSubject: "Add feature")
        let grounded = GroundedChunk(citation: citation, contextText: "Commit: abc123d (abc123def)\nRepo: /repo\nDate: 2026-12-10 10:00")
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "Recent change [cite: commit abc123d | 2026-12-10 10:00]", groundedChunks: [grounded])
        XCTAssertTrue(result.isValid)
        XCTAssertEqual(result.citations.count, 1)
        XCTAssertEqual(result.citations.first?.kind, .gitCommit)
        XCTAssertEqual(result.citations.first?.commitHash, "abc123def")
    }

    func testValidatorRejectsUnknownGitHash() {
        let citation = Citation(kind: .gitCommit, path: "/repo", eventDate: Date(timeIntervalSince1970: 0), eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "msg", commitHash: "abc123def", shortHash: "abc123d", repoPath: "/repo", messageSubject: "Add feature")
        let grounded = GroundedChunk(citation: citation, contextText: "Commit: abc123d (abc123def)")
        let validator = AnswerCitationValidator()
        let result = validator.validate(answerText: "Nope [cite: commit deadbeef | 2026-12-10 10:00]", groundedChunks: [grounded])
        XCTAssertFalse(result.isValid)
    }

    func testContextBuilderFormatsGitEvidence() {
        let chunk = RetrievedChunk(kind: .gitCommit, path: "/repo", chunkIndex: 0, text: "Branch: main", eventTime: Date(timeIntervalSince1970: 0), score: 1.0, source: "git-fts", commitHash: "abc123def", shortHash: "abc123d", repoPath: "/repo", messageSubject: "Fix bug", filesSummary: "README.md (+1 -0)")
        let builder = AnswerContextBuilder()
        let grounded = builder.build(from: [chunk])
        XCTAssertEqual(grounded.count, 1)
        XCTAssertTrue(grounded[0].contextText.contains("Commit hash: abc123d (abc123def)"))
        XCTAssertTrue(grounded[0].contextText.contains("Files touched: README.md (+1 -0)"))
        XCTAssertEqual(grounded[0].citation.kind, .gitCommit)
    }
}

import XCTest
@testable import Keeper

final class PromptBuilderTests: XCTestCase {
    func testPromptContainsGroundingCitationAndNoRecordRules() {
        let builder = PromptBuilder()
        let grounded = [GroundedChunk(citation: Citation(path: "/tmp/a.md", eventDate: nil, eventDateText: "date unknown", chunkIndex: 0, snippet: "hello"), contextText: "File: /tmp/a.md\nDate: date unknown\nExcerpt: hello")]
        let prompt = builder.build(question: "What changed?", groundedChunks: grounded)

        XCTAssertTrue(prompt.system.contains("Answer only from the provided Keeper records."))
        XCTAssertTrue(prompt.system.contains("For every fact you state"))
        XCTAssertTrue(prompt.system.contains("[cite: <file path> | <date>]"))
        XCTAssertTrue(prompt.system.contains("I couldn't find a record for that on this Mac."))
        XCTAssertTrue(prompt.system.contains("Do not use any other knowledge."))

        XCTAssertTrue(prompt.user.contains("What changed?"))
        XCTAssertTrue(prompt.user.contains("File: /tmp/a.md"))
        XCTAssertTrue(prompt.user.contains("Record 1:"))
        XCTAssertTrue(prompt.system.contains("Do not refuse when a record supports the answer."))
        XCTAssertTrue(prompt.system.contains("not only an identifier"))
        XCTAssertTrue(prompt.system.contains("no citation tag, no extra sentence"))
    }
}

import XCTest
@testable import Keeper

@MainActor
final class ConversationViewCitationTests: XCTestCase {

    func testOpenCitationCallsOpenerWithPath() async {
        let opener = FakeCitationOpener(result: true)
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service, citationOpener: opener)
        let citation = Citation(path: "/tmp/plan.md", eventDate: nil, eventDateText: "2026-12-10 14:22", chunkIndex: 0, snippet: "x")

        model.openCitation(citation)

        XCTAssertEqual(opener.openedPaths, ["/tmp/plan.md"])
        XCTAssertNil(model.inlineNotice)
    }

    func testMissingFileShowsPlainInlineNotice() {
        let opener = FakeCitationOpener(result: false)
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service, citationOpener: opener)
        let citation = Citation(path: "/tmp/missing.md", eventDate: nil, eventDateText: "2026-12-10 14:22", chunkIndex: 0, snippet: "x")

        model.openCitation(citation)

        XCTAssertEqual(model.inlineNotice, "Keeper couldn't open that file. It may have moved.")
    }

    func testSuccessfulOpenClearsMissingFileNotice() {
        let opener = FakeCitationOpener(results: [false, true])
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service, citationOpener: opener)
        let citation = Citation(path: "/tmp/file.md", eventDate: nil, eventDateText: "2026-12-10 14:22", chunkIndex: 0, snippet: "x")

        model.openCitation(citation)
        XCTAssertEqual(model.inlineNotice, CitationOpenMessages.missingFile)

        model.openCitation(citation)
        XCTAssertNil(model.inlineNotice)
    }

    func testWorkspaceCitationOpenerRejectsEmptyPath() {
        let opener = WorkspaceCitationOpener()
        // @MainActor method - test is @MainActor
        let citation = Citation(path: "   ", eventDate: nil, eventDateText: "2026-12-10 14:22", chunkIndex: 0, snippet: "x")
        let ok = opener.openCitation(citation)
        XCTAssertFalse(ok)
    }
}

@MainActor
private final class FakeCitationOpener: CitationOpening {
    private var results: [Bool]
    private(set) var openedPaths: [String] = []

    init(result: Bool) { self.results = [result] }
    init(results: [Bool]) { self.results = results }

    func openCitation(_ citation: Citation) -> Bool {
        openedPaths.append(citation.path)
        if results.isEmpty { return false }
        if results.count == 1 { return results[0] }
        return results.removeFirst()
    }
}

private final class FakeChatAnswering: ChatAnswering, @unchecked Sendable {
    let result: Result<ChatAnswer, ChatFailure>
    init(result: Result<ChatAnswer, ChatFailure>) { self.result = result }
    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> { result }
}

import XCTest
@testable import Keeper

@MainActor
final class GitConversationViewModelTests: XCTestCase {
    final class FakeOpener: CitationOpening {
        var opened: [Citation] = []
        var result = true
        func openCitation(_ citation: Citation) -> Bool { opened.append(citation); return result }
    }

    final class FakeChat: ChatAnswering {
        let result: Result<ChatAnswer, ChatFailure>
        init(result: Result<ChatAnswer, ChatFailure>) { self.result = result }
        func answer(question: String) async -> Result<ChatAnswer, ChatFailure> { result }
    }

    func testGitCitationOpensRepoAndMissingShowsPlainMessage() async {
        let citation = Citation(kind: .gitCommit, path: "/repo", eventDate: nil, eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "m", commitHash: "abc123", shortHash: "abc123", repoPath: "/repo", messageSubject: "msg")
        let chat = FakeChat(result: .success(ChatAnswer(text: "ok [cite: commit abc123 | 2026-12-10 10:00]", citations: [citation], route: .foundationModels)))
        let opener = FakeOpener()
        opener.result = false
        let vm = ConversationViewModel(chatService: chat, citationOpener: opener)
        vm.draft = "what changed"
        vm.submitDraft()
        // allow task
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(vm.messages.last?.citations.first?.kind, .gitCommit)
        vm.openCitation(citation)
        XCTAssertEqual(opener.opened.first?.repoPath, "/repo")
        XCTAssertEqual(vm.inlineNotice, CitationOpenMessages.missingRepoFolder)
    }
}

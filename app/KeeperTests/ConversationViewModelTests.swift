import XCTest
@testable import Keeper

@MainActor
final class ConversationViewModelTests: XCTestCase {
    func testInitialStateIsEmpty() {
        let model = ConversationViewModel()

        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertEqual(model.draft, "")
    }

    func testSubmitClearsDraft() {
        let model = ConversationViewModel()
        model.draft = "What changed yesterday?"

        model.submitDraft()

        XCTAssertEqual(model.draft, "")
        XCTAssertEqual(model.messages.count, 1)
        XCTAssertEqual(model.messages.first?.role, .user)
        XCTAssertEqual(model.messages.first?.text, "What changed yesterday?")
    }

    func testSubmitIgnoresEmptyDraft() {
        let model = ConversationViewModel()
        model.draft = "   \n  "

        model.submitDraft()

        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertEqual(model.draft, "   \n  ")
    }

    func testNoResultActionFocusesQuestion() async {
        let model = ConversationViewModel(chatService: StubChatService(result: .failure(.noRecord)))
        model.draft = "what changed?"
        model.submitDraft()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(model.lastKeeperMessageKind, .noRecord)
        XCTAssertEqual(model.actionForLastResult(), .focusQuestion)
    }

    func testUnavailableFailureActionOpensSettings() async {
        let model = ConversationViewModel(chatService: StubChatService(result: .failure(.foundationModelsUnavailable)))
        model.draft = "what changed?"
        model.submitDraft()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(model.lastKeeperMessageKind, .unavailable)
        XCTAssertEqual(model.actionForLastResult(), .openSettings)
    }

    func testTransientFailureActionRetries() async {
        let model = ConversationViewModel(chatService: StubChatService(result: .failure(.storeUnavailable("db"))))
        model.draft = "what changed?"
        model.submitDraft()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(model.lastKeeperMessageKind, .failure)
        XCTAssertEqual(model.actionForLastResult(), .tryAgain)
    }

    func testPauseBannerLinesAndActions() {
        XCTAssertEqual(KeeperPauseBanner.noFullDiskAccess.line, "Keeper is paused because Full Disk Access is not granted.")
        XCTAssertEqual(KeeperPauseBanner.noFullDiskAccess.actionTitle, "Open System Settings")
        XCTAssertEqual(KeeperPauseBanner.paused.line, "Keeper is paused.")
        XCTAssertEqual(KeeperPauseBanner.noPickedFolders.line, "No folders are picked for Keeper to watch.")
    }

    func testRequestFocusQuestionIncrementsTrigger() {
        let model = ConversationViewModel()
        let before = model.focusQuestionTrigger
        model.requestFocusQuestion()
        XCTAssertEqual(model.focusQuestionTrigger, before + 1)
    }
}

private struct StubChatService: ChatAnswering {
    let result: Result<ChatAnswer, ChatFailure>
    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> { result }
}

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
}

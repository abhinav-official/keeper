import XCTest
@testable import Keeper

final class NoRecordAnswerTests: XCTestCase {
    func testNoRecordAnswerHasPlainTextAndNoCitations() {
        let answer = NoRecordAnswer.answer()
        XCTAssertEqual(answer.text, "I couldn't find a record for that on this Mac.")
        XCTAssertTrue(answer.citations.isEmpty)
        XCTAssertEqual(answer.route, .foundationModels)
    }

    func testChatFailureNoRecordUsesPlainMessage() {
        XCTAssertEqual(ChatFailure.noRecord.plainMessage, NoRecordAnswer.text)
    }
}

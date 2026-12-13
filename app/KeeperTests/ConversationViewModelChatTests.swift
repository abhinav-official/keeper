import XCTest
@testable import Keeper

@MainActor
final class ConversationViewModelChatTests: XCTestCase {

    func testSubmitAppendsUserMessageAndClearsDraft() async {
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service)

        model.draft = "What changed yesterday?"
        model.submitDraft()

        XCTAssertEqual(model.draft, "")
        XCTAssertEqual(model.messages.first?.role, .user)
        XCTAssertEqual(model.messages.first?.text, "What changed yesterday?")
        await waitUntilNotAnswering(model)
    }

    func testEmptyOrWhitespaceDoesNotCallService() {
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service)
        model.draft = "   \n  "

        model.submitDraft()

        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertEqual(service.callCount, 0)
        XCTAssertEqual(model.draft, "   \n  ")
    }

    func testWhileAnsweringSubmitIsIgnored() async {
        let service = BlockingChatAnswering()
        let model = ConversationViewModel(chatService: service)
        model.draft = "first question"
        model.submitDraft()

        XCTAssertTrue(model.isAnswering)
        // Let the Task start and reach the blocking service call.
        for _ in 0..<20 where service.callCount == 0 {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        model.draft = "second question"
        model.submitDraft()

        XCTAssertEqual(service.callCount, 1)
        XCTAssertEqual(model.messages.filter { $0.role == .user }.count, 1)

        service.resume(with: .failure(.noRecord))
        await waitUntilNotAnswering(model)
    }

    func testAnsweredStateAddsKeeperMessageWithCitations() async {
        let citations = [
            Citation(path: "/tmp/a.md", eventDate: nil, eventDateText: "2026-12-10 14:22", chunkIndex: 0, snippet: "a"),
            Citation(path: "/tmp/b.md", eventDate: nil, eventDateText: "2026-12-10 15:00", chunkIndex: 1, snippet: "b")
        ]
        let service = FakeChatAnswering(result: .success(ChatAnswer(text: "Answer [cite: /tmp/a.md | 2026-12-10 14:22]", citations: citations, route: .foundationModels)))
        let model = ConversationViewModel(chatService: service)

        model.draft = "What changed?"
        model.submitDraft()
        await waitUntilNotAnswering(model)

        XCTAssertEqual(model.messages.count, 2)
        let answer = model.messages.last
        XCTAssertEqual(answer?.role, .keeper)
        XCTAssertEqual(answer?.kind, .normal)
        XCTAssertEqual(answer?.citations, citations)
        XCTAssertFalse(model.isAnswering)
    }

    func testNoRecordStateUsesCanonicalPlainText() async {
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service)

        model.draft = "Where is the secret file?"
        model.submitDraft()
        await waitUntilNotAnswering(model)

        let answer = model.messages.last
        XCTAssertEqual(answer?.role, .keeper)
        XCTAssertEqual(answer?.kind, .noRecord)
        XCTAssertEqual(answer?.text, "\(NoRecordAnswer.text) \(NoRecordAnswer.detail)")
        XCTAssertTrue(answer?.citations.isEmpty ?? false)
    }

    func testFoundationModelsUnavailableShowsPlainMessage() async {
        let service = FakeChatAnswering(result: .failure(.foundationModelsUnavailable))
        let model = ConversationViewModel(chatService: service)

        model.draft = "question"
        model.submitDraft()
        await waitUntilNotAnswering(model)

        let answer = model.messages.last
        XCTAssertEqual(answer?.kind, .unavailable)
        XCTAssertEqual(answer?.text, ChatFailure.foundationModelsUnavailable.plainMessage)
    }

    func testOtherFailuresShowPlainMessages() async {
        let failures: [ChatFailure] = [.indexUnavailable, .searchUnavailable("x"), .storeUnavailable("y"), .invalidCitations, .byokRequestFailed("network"), .providerFailed("oops")]
        for failure in failures {
            let service = FakeChatAnswering(result: .failure(failure))
            let model = ConversationViewModel(chatService: service)
            model.draft = "question"
            model.submitDraft()
            await waitUntilNotAnswering(model)
            XCTAssertEqual(model.messages.last?.text, failure.plainMessage, "plain message mismatch for \(failure)")
        }
    }

    func testQuestionOverLimitIsTruncatedBeforeServiceCall() async {
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service)
        let longQuestion = String(repeating: "a", count: ChatLimits.maxQuestionChars + 50)
        model.draft = longQuestion

        model.submitDraft()
        await waitUntilNotAnswering(model)

        XCTAssertEqual(service.lastQuestion?.count, ChatLimits.maxQuestionChars)
        XCTAssertEqual(model.messages.first?.text.count, ChatLimits.maxQuestionChars)
        XCTAssertEqual(model.inlineNotice, "Question shortened to fit Keeper's limit.")
    }

    func testAnsweringStateCallbackFires() async {
        let service = FakeChatAnswering(result: .failure(.noRecord))
        let model = ConversationViewModel(chatService: service)
        var states: [Bool] = []
        model.onAnsweringStateChanged = { states.append($0) }

        model.draft = "question"
        model.submitDraft()
        await waitUntilNotAnswering(model)

        XCTAssertEqual(states, [true, false])
    }

    func testInFlightAnswerArrivesAfterPanelWouldClose() async {
        // Simulates close/reopen: no UI involved, but the task is not cancelled and state is retained.
        let service = BlockingChatAnswering()
        let model = ConversationViewModel(chatService: service)
        model.draft = "question"
        model.submitDraft()
        XCTAssertTrue(model.isAnswering)
        XCTAssertEqual(model.messages.count, 1) // user message only

        // "Panel closes" here - nothing to call. State must remain.
        service.resume(with: .success(ChatAnswer(text: "Done [cite: /tmp/a.md | 2026-12-10 10:00]", citations: [Citation(path: "/tmp/a.md", eventDate: nil, eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "x")], route: .foundationModels)))
        await waitUntilNotAnswering(model)

        XCTAssertFalse(model.isAnswering)
        XCTAssertEqual(model.messages.count, 2)
        XCTAssertEqual(model.messages.last?.text, "Done [cite: /tmp/a.md | 2026-12-10 10:00]")
        XCTAssertEqual(model.messages.last?.citations.count, 1)
    }

    func testRetryReRunsInPlaceWithoutAppendingNewMessages() async {
        let service = SequencedChatAnswering(results: [
            .failure(.invalidCitations),
            .success(ChatAnswer(text: "Fixed answer.", citations: [Citation(path: "/tmp/a.md", eventDate: nil, eventDateText: "2026-12-10 10:00", chunkIndex: 0, snippet: "a")], route: .foundationModels))
        ])
        let model = ConversationViewModel(chatService: service)

        model.draft = "What changed?"
        model.submitDraft()
        await waitUntilNotAnswering(model)

        XCTAssertEqual(model.messages.count, 2)
        XCTAssertEqual(model.messages[0].role, .user)
        XCTAssertEqual(model.messages[1].kind, .failure)
        XCTAssertEqual(model.actionForLastResult(), .tryAgain)

        model.retryLastQuestion()
        await waitUntilNotAnswering(model)

        // S16: same turn rerun in place — no duplicate user question, no extra card.
        XCTAssertEqual(model.messages.count, 2)
        XCTAssertEqual(model.messages[0].role, .user)
        XCTAssertEqual(model.messages[0].text, "What changed?")
        XCTAssertEqual(model.messages[1].role, .keeper)
        XCTAssertEqual(model.messages[1].kind, .normal)
        XCTAssertEqual(model.messages[1].text, "Fixed answer.")
        XCTAssertEqual(service.callCount, 2)
        XCTAssertEqual(service.questions, ["What changed?", "What changed?"])
    }

    private func waitUntilNotAnswering(_ model: ConversationViewModel, timeout: TimeInterval = 2.0) async {
        let deadline = Date().addingTimeInterval(timeout)
        while model.isAnswering && Date() < deadline {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

private final class FakeChatAnswering: ChatAnswering, @unchecked Sendable {
    let result: Result<ChatAnswer, ChatFailure>
    private(set) var callCount = 0
    private(set) var lastQuestion: String?

    init(result: Result<ChatAnswer, ChatFailure>) {
        self.result = result
    }

    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        callCount += 1
        lastQuestion = question
        return result
    }
}

private final class BlockingChatAnswering: ChatAnswering, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result<ChatAnswer, ChatFailure>, Never>?
    private var pendingResult: Result<ChatAnswer, ChatFailure>?
    private(set) var callCount = 0

    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        lock.lock()
        callCount += 1
        if let pending = pendingResult {
            pendingResult = nil
            lock.unlock()
            return pending
        }
        lock.unlock()
        return await withCheckedContinuation { cont in
            lock.lock()
            if let pending = pendingResult {
                pendingResult = nil
                continuation = nil
                lock.unlock()
                cont.resume(returning: pending)
            } else {
                continuation = cont
                lock.unlock()
            }
        }
    }

    func resume(with result: Result<ChatAnswer, ChatFailure>) {
        lock.lock()
        if let cont = continuation {
            continuation = nil
            lock.unlock()
            cont.resume(returning: result)
        } else {
            pendingResult = result
            lock.unlock()
        }
    }
}

private final class SequencedChatAnswering: ChatAnswering, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [Result<ChatAnswer, ChatFailure>]
    private(set) var questions: [String] = []
    var callCount: Int { questions.count }

    init(results: [Result<ChatAnswer, ChatFailure>]) {
        self.results = results
    }

    func answer(question: String) async -> Result<ChatAnswer, ChatFailure> {
        lock.lock()
        questions.append(question)
        let result = results.isEmpty ? .failure(.providerFailed("no stub")) : results.removeFirst()
        lock.unlock()
        return result
    }
}
